-- ============================================================
-- 테크마켓 데이터 정제·이관  techmarket(기존) → techmarket_new(새)
--  · 기존 techmarket 스키마는 읽기만 한다 (UPDATE/DELETE 없음)
--  · 전체를 한 트랜잭션으로 묶어, 중간에 하나라도 실패하면 전부 ROLLBACK
--  · 판단 기준
--      고칠 것  : 뜻은 맞는데 모양만 틀림 → 고쳐서 이관 (표기 통일, 날짜·금액 형식, 재계산)
--      지울 것  : 의미 없는 데이터 → 이관하지 않음 (실패한 결제 시도, 수량 0 이하 장바구니, 중복 표기 등)
--      보류할 것: 사람이 판단해야 함 → hold_record 에 원본(raw)과 이유를 남김
--  실행 순서: 2_schema_new.sql → 3_migrate.sql
-- ============================================================
BEGIN;
SET search_path TO techmarket_new;

-- ------------------------------------------------------------
-- 0. 정제용 함수
-- ------------------------------------------------------------
-- 날짜 8가지 형식 → TIMESTAMP (해석 불가·존재하지 않는 날짜 → NULL)
--   YYYY-MM-DD / YYYY-MM-DD HH:MI:SS / YYYY/MM/DD / YYYY/MM/DD HH:MI
--   YYYYMMDD / YYYYMMDDHHMISS / MM-DD-YYYY / YY.MM.DD
CREATE OR REPLACE FUNCTION util_ts(s TEXT) RETURNS TIMESTAMP LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE m TEXT[]; y INT;
BEGIN
  s := trim(s);
  IF s IS NULL OR s = '' THEN RETURN NULL; END IF;
  BEGIN
    m := regexp_match(s, '^(\d{4})[-/](\d{2})[-/](\d{2})(?: (\d{2}):(\d{2})(?::(\d{2}))?)?$');
    IF m IS NOT NULL THEN
      RETURN make_timestamp(m[1]::int, m[2]::int, m[3]::int, coalesce(m[4],'0')::int, coalesce(m[5],'0')::int, coalesce(m[6],'0')::int);
    END IF;
    m := regexp_match(s, '^(\d{4})(\d{2})(\d{2})(?:(\d{2})(\d{2})(\d{2}))?$');
    IF m IS NOT NULL THEN
      RETURN make_timestamp(m[1]::int, m[2]::int, m[3]::int, coalesce(m[4],'0')::int, coalesce(m[5],'0')::int, coalesce(m[6],'0')::int);
    END IF;
    m := regexp_match(s, '^(\d{2})-(\d{2})-(\d{4})$');                       -- MM-DD-YYYY
    IF m IS NOT NULL THEN RETURN make_timestamp(m[3]::int, m[1]::int, m[2]::int, 0, 0, 0); END IF;
    m := regexp_match(s, '^(\d{2})\.(\d{2})\.(\d{2})$');                      -- YY.MM.DD (26 이하 → 20YY)
    IF m IS NOT NULL THEN
      y := m[1]::int; y := CASE WHEN y <= 26 THEN 2000 + y ELSE 1900 + y END;
      RETURN make_timestamp(y, m[2]::int, m[3]::int, 0, 0, 0);
    END IF;
  EXCEPTION WHEN others THEN RETURN NULL;                                   -- 0000-00-00, 02-30 등
  END;
  RETURN NULL;                                                              -- '미입력' 등
END $$;

-- 숫자만 남기기: '1,890,000원' → 1890000 / '1889P' → 1889 / '-500' → -500
CREATE OR REPLACE FUNCTION util_int(s TEXT) RETURNS BIGINT LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN regexp_replace(coalesce(s,''), '[^0-9]', '', 'g') = '' THEN NULL
              ELSE (CASE WHEN trim(s) LIKE '-%' THEN -1 ELSE 1 END)
                   * regexp_replace(s, '[^0-9]', '', 'g')::bigint END
$$;

-- 행 전체를 보류함에 넣기
CREATE OR REPLACE FUNCTION util_hold(t TEXT, k TEXT, why TEXT, r JSONB) RETURNS VOID LANGUAGE sql AS $$
  INSERT INTO hold_record (source_table, source_key, reason, raw) VALUES (t, k, why, r)
$$;

-- ------------------------------------------------------------
-- 1. 회원 member
-- ------------------------------------------------------------
CREATE TEMP TABLE s_member AS
SELECT m.*,
       lower(trim(m.email))                                         AS email_n,
       util_ts(m.join_date)::date                                   AS join_d,
       util_ts(m.birth)::date                                       AS birth_d,
       CASE upper(trim(coalesce(m.grade,'')))
            WHEN 'VIP' THEN 'VIP'
            WHEN 'GOLD' THEN 'GOLD'     WHEN '골드' THEN 'GOLD'
            WHEN 'SILVER' THEN 'SILVER' WHEN '실버' THEN 'SILVER'
            ELSE 'BRONZE' END                                       AS grade_n,   -- '일반', '', NULL → BRONZE
       util_int(m.point)                                            AS point_n,
       CASE WHEN m.is_deleted IN ('1','Y') THEN 'WITHDRAWN' ELSE 'ACTIVE' END AS status_n,
       '0' || m.phone::text                                         AS phone_digits,
       row_number() OVER (PARTITION BY lower(trim(m.email)) ORDER BY m.member_id) AS email_rank
FROM techmarket.member m;

SELECT util_hold('member', member_id::text, '이메일 형식 오류(@ 없음) - 로그인 불가, 본인 확인 필요', to_jsonb(s))
FROM s_member s WHERE email_n !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$';
SELECT util_hold('member', member_id::text, '이메일 중복 - 먼저 등록된 회원만 이관, 동일인 여부 확인 필요', to_jsonb(s))
FROM s_member s WHERE email_n ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' AND email_rank > 1;
SELECT util_hold('member', member_id::text, '가입일 해석 불가', to_jsonb(s))
FROM s_member s WHERE email_n ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' AND email_rank = 1 AND join_d IS NULL;

INSERT INTO member (member_id, email, password_hash, name, phone, birth, address, grade, point, join_date, status)
SELECT member_id, email_n,
       'sha256$' || encode(sha256(convert_to(password, 'UTF8')), 'hex'),     -- 원문 대신 해시 (실서비스는 bcrypt 등 + salt 권장)
       name,
       CASE WHEN phone_digits ~ '^01[0-9]{9}$'
            THEN substr(phone_digits,1,3)||'-'||substr(phone_digits,4,4)||'-'||substr(phone_digits,8,4) END,
       CASE WHEN birth_d BETWEEN DATE '1900-01-01' AND join_d THEN birth_d END,  -- 미입력·0000-00-00·가입일 이후 → NULL
       address, grade_n,
       GREATEST(coalesce(point_n, 0), 0),                                      -- 음수(-500)·NULL → 0
       join_d, status_n
FROM s_member
WHERE email_n ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' AND email_rank = 1 AND join_d IS NOT NULL;

INSERT INTO point_history (member_id, change, reason, created_at)
SELECT member_id, point, '이관 시점 잔액', join_date FROM member WHERE point > 0;

-- ------------------------------------------------------------
-- 2. 카테고리 category  (중복·순환·없는 부모 정리)
--    27 가전 → 1 가전 / 28 디지털기기 → 2 디지털 / 29 '노트북 ' → 3 노트북 (병합)
--    3 노트북: 부모 29(순환) → 2 디지털 / '노트북(중복ID)' 행 삭제 / 30 기타: 부모 99(없음) → 대분류
-- ------------------------------------------------------------
CREATE TEMP TABLE cat_merge (old_id INT, new_id INT);
INSERT INTO cat_merge VALUES (27,1),(28,2),(29,3);

INSERT INTO category (cat_id, cat_name, parent_id, depth, is_active)
SELECT cat_id, trim(cat_name), NULL::int, 1, upper(coalesce(use_yn,'Y')) <> 'N'
FROM techmarket.category
WHERE parent_id IS NULL AND cat_id NOT IN (SELECT old_id FROM cat_merge)
UNION ALL
SELECT 30, '기타', NULL::int, 1, TRUE;                                            -- 없는 부모 99 → 대분류로

INSERT INTO category (cat_id, cat_name, parent_id, depth, is_active)        -- depth는 트리거가 계산
SELECT DISTINCT ON (c.cat_id) c.cat_id, trim(c.cat_name),
       CASE WHEN c.cat_id = 3 THEN 2 ELSE c.parent_id END, 2,
       upper(coalesce(c.use_yn,'Y')) <> 'N'
FROM techmarket.category c
WHERE c.parent_id IS NOT NULL
  AND c.cat_id NOT IN (SELECT old_id FROM cat_merge)
  AND c.cat_id <> 30
  AND c.cat_name NOT LIKE '%중복ID%'
ORDER BY c.cat_id;

-- ------------------------------------------------------------
-- 3. 판매자 seller  ('디지털 몰'='디지털몰', '테크샵 '='테크샵')
-- ------------------------------------------------------------
INSERT INTO seller (seller_name)
SELECT DISTINCT ON (lower(regexp_replace(seller_name, '\s', '', 'g')))
       regexp_replace(trim(seller_name), '\s+', '', 'g')
FROM techmarket.product WHERE seller_name IS NOT NULL
ORDER BY lower(regexp_replace(seller_name, '\s', '', 'g'));

-- ------------------------------------------------------------
-- 4. 상품 product
--    카테고리: 상품의 카테고리 이름(text)이 cat_id보다 정확 → 이름 기준으로 연결
--              '옷'→의류, '책'→도서, 'PC'·'전자'→디지털 (세부 분류는 담당자 확인)
--    가격: '1,290,000원' → 1290000 / 판매가 > 정가 → 정가로 / 판매가 ≤ 0 → 정가로
--    재고: 음수 → 0 / 상태: SALE·1→판매중, soldout→품절, 중지→판매중지 (재고 0이면 트리거가 품절 처리)
-- ------------------------------------------------------------
CREATE TEMP TABLE s_product AS
SELECT p.*,
       util_int(p.price)                                                   AS list_n,
       coalesce(c.cat_id, cm.new_id)                                       AS cat_n,
       s.seller_id                                                         AS seller_n
FROM techmarket.product p
LEFT JOIN category c
       ON c.cat_name = CASE p.category WHEN '옷' THEN '의류' WHEN '책' THEN '도서'
                                       WHEN 'PC' THEN '디지털' WHEN '전자' THEN '디지털'
                                       ELSE trim(p.category) END
LEFT JOIN cat_merge cm ON false
LEFT JOIN seller s ON s.name_key = lower(regexp_replace(p.seller_name, '\s', '', 'g'));

SELECT util_hold('product', product_id::text, '카테고리를 정할 수 없음', to_jsonb(s)) FROM s_product s WHERE cat_n IS NULL;
SELECT util_hold('product', product_id::text, '정가 해석 불가', to_jsonb(s)) FROM s_product s WHERE cat_n IS NOT NULL AND (list_n IS NULL OR list_n <= 0);

INSERT INTO product (product_id, product_name, cat_id, seller_id, list_price, sale_price, stock, status, reg_date)
SELECT product_id, trim(product_name), cat_n, seller_n, list_n,
       CASE WHEN sale_price IS NULL OR sale_price <= 0 OR sale_price > list_n THEN list_n ELSE sale_price END,
       GREATEST(coalesce(stock,0), 0),
       CASE WHEN status IN ('판매중','SALE','1') THEN '판매중'
            WHEN status IN ('품절','soldout')     THEN '품절'
            ELSE '판매중지' END,
       util_ts(reg_date)::date
FROM s_product
WHERE cat_n IS NOT NULL AND list_n > 0;

-- ------------------------------------------------------------
-- 5. 쿠폰 coupon
--    coupon_id 24가 두 번 → 이름이 '쿠폰 25'인 행을 25번으로 (번호 누락 복구)
--    할인 종류: %·RATE·rate → RATE / AMT·원 → AMOUNT / 최소주문 NULL → 0
--    정률 1~100 밖(150·120·-10), 시작일 > 종료일 → 보류
-- ------------------------------------------------------------
CREATE TEMP TABLE s_coupon AS
SELECT CASE WHEN coupon_id = 24 AND coupon_name LIKE '%25' THEN 25 ELSE coupon_id END AS coupon_id_n,
       c.*,
       CASE WHEN upper(discount_type) IN ('%','RATE') THEN 'RATE' ELSE 'AMOUNT' END AS type_n,
       util_ts(start_date)::date AS start_d, util_ts(end_date)::date AS end_d
FROM techmarket.coupon c;

SELECT util_hold('coupon', coupon_id_n::text, '할인율이 1~100% 범위 밖', to_jsonb(s))
FROM s_coupon s WHERE (type_n = 'RATE' AND discount_rate NOT BETWEEN 1 AND 100) OR (type_n = 'AMOUNT' AND discount_rate <= 0);
SELECT util_hold('coupon', coupon_id_n::text, '사용 시작일이 종료일보다 늦음', to_jsonb(s))
FROM s_coupon s WHERE NOT ((type_n = 'RATE' AND discount_rate NOT BETWEEN 1 AND 100) OR (type_n = 'AMOUNT' AND discount_rate <= 0))
  AND (start_d IS NULL OR end_d IS NULL OR start_d > end_d);

INSERT INTO coupon (coupon_id, coupon_name, discount_type, discount_value, min_order_amount, start_date, end_date)
SELECT coupon_id_n, coupon_name, type_n, discount_rate, coalesce(min_order, 0), start_d, end_d
FROM s_coupon
WHERE NOT ((type_n = 'RATE' AND discount_rate NOT BETWEEN 1 AND 100) OR (type_n = 'AMOUNT' AND discount_rate <= 0))
  AND start_d <= end_d;

-- ------------------------------------------------------------
-- 6. 주문 orders / 주문상품 order_item
-- ------------------------------------------------------------
CREATE TEMP TABLE s_order AS
SELECT o.*, util_ts(o.order_date) AS ordered_n,
       CASE status WHEN '주문완료' THEN '주문접수'
                   WHEN 'PAID' THEN '결제완료'   WHEN '결제완료' THEN '결제완료'
                   WHEN '3' THEN '배송준비'      WHEN '배송준비' THEN '배송준비'
                   WHEN 'SHIPPING' THEN '배송중' WHEN '배송중' THEN '배송중'
                   WHEN '5' THEN '배송완료'      WHEN '배송완료' THEN '배송완료'
                   WHEN 'DONE' THEN '구매확정'
                   WHEN '취소' THEN '취소'       WHEN '반품' THEN '반품' END AS status_n,
       count(*) OVER (PARTITION BY o.order_id) AS dup_cnt
FROM techmarket.orders o;

-- 주문상품: 없는 상품·수량 0 이하·수량 100 초과(999 입력 오류)·가격 0 이하 줄은 보류 / 같은 주문의 같은 상품은 한 줄로 합침
CREATE TEMP TABLE s_item AS
SELECT d.*, (p.product_id IS NOT NULL) AS product_ok
FROM techmarket.order_detail d LEFT JOIN product p USING (product_id);

SELECT util_hold('order_detail', detail_id::text, '없는 상품(상품 테이블에 없음)', to_jsonb(s)) FROM s_item s WHERE NOT product_ok;
SELECT util_hold('order_detail', detail_id::text, '수량 0 이하', to_jsonb(s)) FROM s_item s WHERE product_ok AND (qty IS NULL OR qty <= 0);
SELECT util_hold('order_detail', detail_id::text, '단가 0 이하', to_jsonb(s)) FROM s_item s WHERE product_ok AND qty > 0 AND (price IS NULL OR price <= 0);
SELECT util_hold('order_detail', detail_id::text, '비정상 수량(' || qty || '개, 입력 오류 의심)', to_jsonb(s)) FROM s_item s WHERE product_ok AND qty > 100 AND price > 0;

CREATE TEMP TABLE s_item_ok AS
SELECT min(detail_id) AS order_item_id, order_id, product_id,
       min(price) AS unit_price, sum(qty) AS qty, count(*) AS merged, count(DISTINCT price) AS price_kinds
FROM s_item WHERE product_ok AND qty BETWEEN 1 AND 100 AND price > 0
GROUP BY order_id, product_id;
SELECT util_hold('order_detail', order_id||'/'||product_id, '같은 주문·상품인데 단가가 다름(합치지 못함)', to_jsonb(s))
FROM s_item_ok s WHERE price_kinds > 1;
DELETE FROM s_item_ok WHERE price_kinds > 1;

-- 결제 후보: 성공(완료·SUCCESS·Y) + 규칙 안의 결제수단 + 주문 시각 이후
CREATE TEMP TABLE s_pay AS
SELECT row_number() OVER (ORDER BY p.pay_id, p.ctid)::int AS pk,   -- 원본 pay_id가 중복(40건)이라 새 결제번호 부여
       p.*, util_ts(p.pay_date) AS paid_n,
       CASE WHEN p.pay_method IN ('카드','CARD','card') THEN '카드'
            WHEN p.pay_method IN ('계좌이체','무통장')   THEN '계좌이체'
            WHEN p.pay_method IN ('카카오페이','kakaopay','네이버페이','토스') THEN '간편결제' END AS method_n,
       CASE WHEN p.pay_method IN ('카카오페이','kakaopay') THEN '카카오페이'
            WHEN p.pay_method = '네이버페이' THEN '네이버페이' WHEN p.pay_method = '토스' THEN '토스' END AS easy_n,
       p.pay_status IN ('완료','SUCCESS','Y') AS success
FROM techmarket.payment p;

-- 주문을 이관할 수 있는지 판정
CREATE TEMP TABLE s_order_chk AS
SELECT o.*,
       (m.member_id IS NOT NULL) AS member_ok,
       (SELECT count(*) FROM s_item_ok i WHERE i.order_id = o.order_id) AS item_cnt,
       (SELECT min(p.pk) FROM s_pay p
          WHERE p.order_id = o.order_id AND p.success AND p.method_n IS NOT NULL
            AND p.paid_n >= o.ordered_n
            AND p.paid_n = (SELECT min(p2.paid_n) FROM s_pay p2 WHERE p2.order_id = o.order_id AND p2.success
                              AND p2.method_n IS NOT NULL AND p2.paid_n >= o.ordered_n)) AS pay_id_ok
FROM s_order o LEFT JOIN member m ON m.member_id = o.member_id;

CREATE TEMP TABLE s_order_hold AS
SELECT o.*, CASE
   WHEN dup_cnt > 1                 THEN '주문번호 중복(어느 쪽이 맞는지 판단 불가)'
   WHEN NOT member_ok               THEN '없는 회원 또는 보류된 회원의 주문'
   WHEN ordered_n IS NULL           THEN '주문일 해석 불가'
   WHEN status_n IS NULL            THEN '알 수 없는 주문 상태'
   WHEN item_cnt = 0                THEN '유효한 주문상품이 없음'
   WHEN status_n NOT IN ('주문접수','취소') AND pay_id_ok IS NULL
                                    THEN '결제 완료 기록이 없는데 ' || status_n || ' 상태'
   WHEN status_n = '주문접수' AND pay_id_ok IS NOT NULL
                                    THEN '결제가 끝났는데 주문접수 상태'
   END AS why
FROM s_order_chk o;
SELECT util_hold('orders', order_id::text, why, to_jsonb(s)) FROM s_order_hold s WHERE why IS NOT NULL;

-- 쿠폰: 이관된 쿠폰 + 최소주문금액 + 사용기간을 모두 만족해야 할인 인정 (할인액은 규칙대로 재계산)
CREATE TEMP TABLE s_order_ok AS
SELECT o.order_id, o.member_id, o.ordered_n, o.status_n, o.ship_address, o.pay_id_ok,
       o.coupon_id AS coupon_old, o.discount AS discount_old, o.total_price AS total_old,
       t.total,
       c.coupon_id AS coupon_ok,
       CASE WHEN c.coupon_id IS NULL THEN 0
            WHEN c.discount_type = 'RATE' THEN LEAST(round(t.total * c.discount_value / 100.0)::int, t.total)
            ELSE LEAST(c.discount_value, t.total) END AS discount
FROM s_order_hold o
JOIN (SELECT order_id, sum(unit_price::bigint * qty)::int AS total FROM s_item_ok GROUP BY order_id) t USING (order_id)
LEFT JOIN coupon c ON c.coupon_id = o.coupon_id
                  AND t.total >= c.min_order_amount
                  AND o.ordered_n::date BETWEEN c.start_date AND c.end_date
WHERE o.why IS NULL;

SELECT util_hold('orders.coupon', order_id::text,
       '쿠폰 근거 없는 할인(없는/보류된 쿠폰, 기간·최소금액 불충족) → 할인 0으로 이관', to_jsonb(s))
FROM s_order_ok s WHERE coupon_old IS NOT NULL AND coupon_ok IS NULL;

-- 발급 쿠폰: 회원의 coupon_list('20,53') + 실제 사용한 쿠폰. 사용 1건마다 발급 1장
CREATE TEMP TABLE s_issue_src AS
SELECT DISTINCT m.member_id, x::int AS coupon_id
FROM s_member m JOIN member mm ON mm.member_id = m.member_id,
     LATERAL unnest(string_to_array(m.coupon_list, ',')) x
WHERE trim(x) ~ '^\d+$';
SELECT util_hold('member.coupon_list', member_id::text||'/'||coupon_id, '없는 쿠폰 번호가 발급 목록에 있음', to_jsonb(s))
FROM s_issue_src s WHERE coupon_id NOT IN (SELECT coupon_id FROM coupon);

CREATE TEMP TABLE s_use AS
SELECT order_id, member_id, coupon_ok AS coupon_id, ordered_n,
       row_number() OVER (PARTITION BY member_id, coupon_ok ORDER BY ordered_n, order_id) AS k
FROM s_order_ok WHERE coupon_ok IS NOT NULL;

CREATE TEMP TABLE s_issue AS
SELECT member_id, coupon_id, k
FROM (SELECT member_id, coupon_id, generate_series(1, GREATEST(n_list, n_use)) AS k
      FROM (SELECT coalesce(a.member_id, b.member_id) member_id, coalesce(a.coupon_id, b.coupon_id) coupon_id,
                   CASE WHEN a.member_id IS NULL THEN 0 ELSE 1 END n_list, coalesce(b.n,0) n_use
            FROM (SELECT * FROM s_issue_src WHERE coupon_id IN (SELECT coupon_id FROM coupon)) a
            FULL JOIN (SELECT member_id, coupon_id, count(*) n FROM s_use GROUP BY 1,2) b
                   ON a.member_id = b.member_id AND a.coupon_id = b.coupon_id) z) g;

ALTER TABLE s_issue ADD COLUMN issue_id SERIAL;
INSERT INTO member_coupon (issue_id, member_id, coupon_id, issued_at)
SELECT i.issue_id, i.member_id, i.coupon_id,
       LEAST(coalesce(u.ordered_n, now()::timestamp), m.join_date::timestamp)
FROM s_issue i JOIN member m USING (member_id)
LEFT JOIN s_use u ON u.member_id = i.member_id AND u.coupon_id = i.coupon_id AND u.k = i.k;
SELECT setval(pg_get_serial_sequence('member_coupon','issue_id'), (SELECT max(issue_id) FROM member_coupon));

INSERT INTO orders (order_id, member_id, ordered_at, status, member_coupon_id, total_amount, discount_amount, ship_receiver, ship_address)
SELECT o.order_id, o.member_id, o.ordered_n, o.status_n, i.issue_id, o.total, o.discount, NULL, o.ship_address
FROM s_order_ok o
LEFT JOIN s_use u ON u.order_id = o.order_id
LEFT JOIN s_issue i ON i.member_id = u.member_id AND i.coupon_id = u.coupon_id AND i.k = u.k;

INSERT INTO order_item (order_item_id, order_id, product_id, unit_price, qty)
SELECT order_item_id, order_id, product_id, unit_price, qty
FROM s_item_ok WHERE order_id IN (SELECT order_id FROM orders);

-- ------------------------------------------------------------
-- 7. 결제 payment / 환불 refund
--    주문당 1건: 주문 시각 이후 가장 먼저 성공한 결제
--    금액은 규칙(총액 - 할인)으로 재계산 / 카드번호는 뒤 4자리만
--    대기·실패 결제 시도 → 지울 것 / 같은 주문의 두 번째 성공 결제·휴대폰 결제 → 보류
-- ------------------------------------------------------------
INSERT INTO payment (payment_id, order_id, method, easy_pay, amount, paid_at, card_last4)
SELECT p.pk, o.order_id, p.method_n, p.easy_n,
       o.total_amount - o.discount_amount, p.paid_n,
       CASE WHEN p.method_n = '카드' AND regexp_replace(coalesce(p.card_no,''), '\D', '', 'g') ~ '\d{4}$'
            THEN right(regexp_replace(p.card_no, '\D', '', 'g'), 4) END
FROM orders o JOIN s_order_ok ok USING (order_id) JOIN s_pay p ON p.pk = ok.pay_id_ok;

SELECT util_hold('payment', p.pay_id::text,
       CASE WHEN p.method_n IS NULL THEN '규칙에 없는 결제수단(' || p.pay_method || ')'
            WHEN p.paid_n IS NULL THEN '결제일 해석 불가'
            WHEN o.order_id IS NULL THEN '이관되지 않은(없는·보류) 주문의 성공 결제'
            WHEN p.paid_n < o.ordered_at THEN '결제 시각이 주문 시각보다 이름'
            ELSE '같은 주문에 두 번째 성공 결제(중복 결제 의심)' END, to_jsonb(p))
FROM s_pay p LEFT JOIN orders o USING (order_id)
WHERE p.success AND p.pk NOT IN (SELECT payment_id FROM payment);

-- 취소·반품 주문은 결제 금액 전액 환불로 기록 (환불 시각: 취소 기록이 있으면 그 시각, 없으면 결제 시각)
INSERT INTO refund (payment_id, amount, reason, refunded_at)
SELECT pm.payment_id, pm.amount, o.status,
       GREATEST(pm.paid_at, coalesce((SELECT max(c.paid_n) FROM s_pay c
                                       WHERE c.order_id = o.order_id AND c.pay_status = '취소'), pm.paid_at))
FROM orders o JOIN payment pm USING (order_id)
WHERE o.status IN ('취소','반품');

-- ------------------------------------------------------------
-- 8. 배송 delivery
--    택배사: CJ → CJ대한통운 / 상태: 완료·DELIVERED → 배송완료
--    주문당 1건, 결제된 주문만, 출고일 ≥ 결제일, 도착일 ≥ 출고일, (택배사, 운송장) 중복 금지
-- ------------------------------------------------------------
INSERT INTO courier (courier_name)
SELECT DISTINCT CASE WHEN courier = 'CJ' THEN 'CJ대한통운' ELSE courier END FROM techmarket.delivery ORDER BY 1;

CREATE TEMP TABLE s_del AS
SELECT d.*, c.courier_id,
       util_ts(d.ship_date)::date AS ship_n, util_ts(d.arrive_date)::date AS arrive_n,
       CASE WHEN d.status IN ('완료','DELIVERED','배송완료') THEN '배송완료' ELSE d.status END AS status_n,
       p.paid_at
FROM techmarket.delivery d
JOIN courier c ON c.courier_name = CASE WHEN d.courier = 'CJ' THEN 'CJ대한통운' ELSE d.courier END
LEFT JOIN payment p ON p.order_id = d.order_id;

CREATE TEMP TABLE s_del_chk AS
SELECT d.*, CASE
   WHEN paid_at IS NULL                                     THEN '결제되지 않은(또는 이관되지 않은) 주문의 배송'
   WHEN ship_n IS NULL AND status_n <> '배송준비'            THEN '출고일 없음'
   WHEN ship_n < paid_at::date                              THEN '출고일이 결제일보다 이름'
   WHEN arrive_n < ship_n                                   THEN '도착일이 출고일보다 이름'
   WHEN status_n = '배송완료' AND arrive_n IS NULL           THEN '배송완료인데 도착일 없음'
   END AS why
FROM s_del d;
-- 남은 후보 중 주문당 첫 건, 운송장 중복이면 첫 건만
UPDATE s_del_chk d SET why = '같은 주문의 두 번째 배송(분할배송은 범위 밖)'
WHERE why IS NULL AND delivery_id <> (SELECT min(delivery_id) FROM s_del_chk x WHERE x.order_id = d.order_id AND x.why IS NULL);
UPDATE s_del_chk d SET why = '운송장 번호 중복(같은 택배사)'
WHERE why IS NULL AND delivery_id <> (SELECT min(delivery_id) FROM s_del_chk x
                                      WHERE x.courier_id = d.courier_id AND x.tracking_no = d.tracking_no AND x.why IS NULL);
SELECT util_hold('delivery', delivery_id::text, why, to_jsonb(s)) FROM s_del_chk s WHERE why IS NOT NULL;

INSERT INTO delivery (delivery_id, order_id, courier_id, tracking_no, shipped_at, arrived_at, status)
SELECT delivery_id, order_id, courier_id, tracking_no, ship_n,
       CASE WHEN status_n IN ('배송완료','반송') THEN arrive_n END, status_n
FROM s_del_chk WHERE why IS NULL;

-- 주문 상태 이력 복원: 주문접수 → (결제완료) → (현재 상태)
INSERT INTO order_status_history (order_id, status, changed_at, memo)
SELECT order_id, '주문접수', ordered_at, '이관 복원' FROM orders
UNION ALL
SELECT o.order_id, '결제완료', p.paid_at, '이관 복원' FROM orders o JOIN payment p USING (order_id)
UNION ALL
SELECT o.order_id, o.status,
       coalesce(r.refunded_at, d.arrived_at::timestamp, d.shipped_at::timestamp, p.paid_at, o.ordered_at), '이관 복원(현재 상태)'
FROM orders o LEFT JOIN payment p USING (order_id) LEFT JOIN refund r ON r.payment_id = p.payment_id
LEFT JOIN delivery d USING (order_id)
WHERE o.status NOT IN ('주문접수','결제완료');

-- ------------------------------------------------------------
-- 9. 리뷰 review
--    평점 1~5 밖 → 보류 / 탈퇴 회원 리뷰 → 보류(노출 정책 결정 필요)
--    구매·배송완료된 주문상품과 1:1 연결, 근거가 없으면 보류
-- ------------------------------------------------------------
CREATE TEMP TABLE s_rev AS
SELECT r.*, util_ts(r.write_date)::date AS written_n,
       count(*) OVER (PARTITION BY r.review_id) AS dup_cnt,
       row_number() OVER (PARTITION BY r.review_id ORDER BY r.ctid) AS dup_rn,
       m.status AS member_status, (p.product_id IS NOT NULL) AS product_ok
FROM techmarket.review r LEFT JOIN member m USING (member_id) LEFT JOIN product p USING (product_id);

CREATE TEMP TABLE s_rev_chk AS
SELECT r.*, CASE
   WHEN dup_rn > 1                       THEN '리뷰 번호 중복'
   WHEN member_status IS NULL            THEN '없는(또는 보류된) 회원의 리뷰'
   WHEN member_status = 'WITHDRAWN'      THEN '탈퇴 회원의 리뷰(노출 정책 결정 필요)'
   WHEN NOT product_ok                   THEN '없는 상품의 리뷰'
   WHEN rating IS NULL OR rating NOT BETWEEN 1 AND 5 THEN '평점이 1~5 범위 밖(' || coalesce(rating::text,'NULL') || ')'
   WHEN written_n IS NULL                THEN '작성일 해석 불가'
   END AS why
FROM s_rev r;

-- 같은 회원·상품의 리뷰를 배송완료된 주문상품에 순서대로 하나씩 연결
CREATE TEMP TABLE s_rev_match AS
WITH r AS (SELECT review_id, member_id, product_id,
                  row_number() OVER (PARTITION BY member_id, product_id ORDER BY written_n, review_id) k
           FROM s_rev_chk WHERE why IS NULL),
     i AS (SELECT i.order_item_id, o.member_id, i.product_id,
                  row_number() OVER (PARTITION BY o.member_id, i.product_id ORDER BY o.ordered_at, i.order_item_id) k
           FROM order_item i JOIN orders o USING (order_id) WHERE o.status IN ('배송완료','구매확정'))
SELECT r.review_id, i.order_item_id FROM r LEFT JOIN i USING (member_id, product_id, k);

UPDATE s_rev_chk c SET why = '구매·배송완료 근거 없음(사지 않았거나 배송 전)'
FROM s_rev_match m WHERE m.review_id = c.review_id AND c.why IS NULL AND m.order_item_id IS NULL;
SELECT util_hold('review', review_id::text, why, to_jsonb(s)) FROM s_rev_chk s WHERE why IS NOT NULL;

INSERT INTO review (review_id, order_item_id, member_id, product_id, rating, content, written_at)
SELECT c.review_id, m.order_item_id, c.member_id, c.product_id, c.rating, NULLIF(trim(c.content), ''), c.written_n
FROM s_rev_chk c JOIN s_rev_match m USING (review_id) WHERE c.why IS NULL;

-- ------------------------------------------------------------
-- 10. 장바구니 cart
--     없는 회원·상품, 수량 0 이하 → 지울 것 / 같은 회원·상품 여러 줄 → 한 줄로 합침(수량 합, 처음 담은 날)
-- ------------------------------------------------------------
INSERT INTO cart (member_id, product_id, qty, added_at)
SELECT c.member_id, c.product_id, sum(c.qty), min(util_ts(c.add_date)::date)
FROM techmarket.cart c
JOIN member m ON m.member_id = c.member_id AND m.status = 'ACTIVE'
JOIN product p ON p.product_id = c.product_id
WHERE c.qty >= 1 AND util_ts(c.add_date) IS NOT NULL
GROUP BY c.member_id, c.product_id;

COMMIT;
