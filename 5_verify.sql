-- ============================================================
-- 무결성 검증 (techmarket_new)
--  A. 이관된 데이터가 규칙을 지키는지 확인 → 모두 0건이어야 정상
--  B. 규칙을 어기는 데이터를 일부러 넣어 보고 DB가 막는지 확인 → 모두 "차단"이어야 정상
--     (B는 SAVEPOINT 안에서 시도 후 되돌리므로 데이터는 바뀌지 않음)
-- ============================================================
SET search_path TO techmarket_new;

-- A. 규칙 위반 건수 (전부 0이어야 함)
SELECT 'A01 이메일 중복' AS 검증, count(*) AS 위반 FROM (SELECT email FROM member GROUP BY 1 HAVING count(*)>1) x
UNION ALL SELECT 'A02 등급 4가지 외', count(*) FROM member WHERE grade NOT IN ('BRONZE','SILVER','GOLD','VIP')
UNION ALL SELECT 'A03 포인트 음수', count(*) FROM member WHERE point < 0
UNION ALL SELECT 'A04 비밀번호 원문(해시 아님)', count(*) FROM member WHERE password_hash NOT LIKE 'sha256$%'
UNION ALL SELECT 'A05 카테고리 4단계 이상·순환', count(*) FROM category c WHERE depth > 3 OR (parent_id IS NOT NULL AND depth <> (SELECT depth+1 FROM category p WHERE p.cat_id=c.parent_id))
UNION ALL SELECT 'A06 판매가 > 정가', count(*) FROM product WHERE sale_price > list_price
UNION ALL SELECT 'A07 재고 0인데 판매중', count(*) FROM product WHERE stock = 0 AND status = '판매중'
UNION ALL SELECT 'A08 정률 쿠폰 1~100 밖', count(*) FROM coupon WHERE discount_type='RATE' AND discount_value NOT BETWEEN 1 AND 100
UNION ALL SELECT 'A09 쿠폰 시작일 > 종료일', count(*) FROM coupon WHERE start_date > end_date
UNION ALL SELECT 'A10 발급 쿠폰 1장을 2번 사용', count(*) FROM (SELECT member_coupon_id FROM orders WHERE member_coupon_id IS NOT NULL GROUP BY 1 HAVING count(*)>1) x
UNION ALL SELECT 'A11 남의 쿠폰 사용', count(*) FROM orders o JOIN member_coupon mc ON mc.issue_id=o.member_coupon_id WHERE mc.member_id <> o.member_id
UNION ALL SELECT 'A12 주문 총액 ≠ 주문상품 합계', count(*) FROM v_order_amount WHERE item_total <> total_amount
UNION ALL SELECT 'A13 할인액 > 주문금액', count(*) FROM orders WHERE discount_amount > total_amount
UNION ALL SELECT 'A14 주문상품 없는 주문', count(*) FROM orders o WHERE NOT EXISTS (SELECT 1 FROM order_item i WHERE i.order_id=o.order_id)
UNION ALL SELECT 'A15 결제금액 ≠ 총액-할인', count(*) FROM payment p JOIN v_order_amount v USING (order_id) WHERE p.amount <> v.pay_amount
UNION ALL SELECT 'A16 주문 1건에 결제 2건 이상', count(*) FROM (SELECT order_id FROM payment GROUP BY 1 HAVING count(*)>1) x
UNION ALL SELECT 'A17 결제 시각 < 주문 시각', count(*) FROM payment p JOIN orders o USING (order_id) WHERE p.paid_at < o.ordered_at
UNION ALL SELECT 'A18 결제 없는 결제완료 이후 주문', count(*) FROM orders o WHERE status NOT IN ('주문접수','취소') AND NOT EXISTS (SELECT 1 FROM payment p WHERE p.order_id=o.order_id)
UNION ALL SELECT 'A19 카드번호 전체 저장', count(*) FROM payment WHERE card_last4 IS NOT NULL AND length(card_last4) <> 4
UNION ALL SELECT 'A20 결제 없는 주문의 배송', count(*) FROM delivery d WHERE NOT EXISTS (SELECT 1 FROM payment p WHERE p.order_id=d.order_id)
UNION ALL SELECT 'A21 출고일 < 결제일', count(*) FROM delivery d JOIN payment p USING (order_id) WHERE d.shipped_at < p.paid_at::date
UNION ALL SELECT 'A22 도착일 < 출고일', count(*) FROM delivery WHERE arrived_at < shipped_at
UNION ALL SELECT 'A23 운송장 중복(같은 택배사)', count(*) FROM (SELECT courier_id, tracking_no FROM delivery GROUP BY 1,2 HAVING count(*)>1) x
UNION ALL SELECT 'A24 평점 1~5 밖', count(*) FROM review WHERE rating NOT BETWEEN 1 AND 5
UNION ALL SELECT 'A25 구매·배송완료 근거 없는 리뷰', count(*) FROM review r WHERE NOT EXISTS (SELECT 1 FROM order_item i JOIN orders o USING (order_id) WHERE i.order_item_id=r.order_item_id AND o.member_id=r.member_id AND i.product_id=r.product_id AND o.status IN ('배송완료','구매확정'))
UNION ALL SELECT 'A26 장바구니 같은 상품 여러 줄', count(*) FROM (SELECT member_id, product_id FROM cart GROUP BY 1,2 HAVING count(*)>1) x
UNION ALL SELECT 'A27 장바구니 수량 1 미만', count(*) FROM cart WHERE qty < 1;

-- B. 규칙 위반 시도 → DB가 막는지 (결과 표: 시도 / 결과 / DB 메시지)
CREATE OR REPLACE FUNCTION pg_temp.try(label TEXT, stmt TEXT) RETURNS TABLE(시도 TEXT, 결과 TEXT, DB메시지 TEXT) LANGUAGE plpgsql AS $$
BEGIN
  BEGIN
    EXECUTE stmt;
    RAISE EXCEPTION 'NOT_BLOCKED';
  EXCEPTION
    WHEN raise_exception THEN
      IF SQLERRM = 'NOT_BLOCKED' THEN RETURN QUERY SELECT label, '❌ 통과(문제)', ''; RETURN;
      ELSE RETURN QUERY SELECT label, '✅ 차단', SQLERRM; RETURN; END IF;
    WHEN others THEN RETURN QUERY SELECT label, '✅ 차단', SQLERRM; RETURN;
  END;
END $$;

SELECT * FROM pg_temp.try('B01 같은 이메일로 가입',
  $q$INSERT INTO member (member_id,email,password_hash,name,join_date) SELECT 99999, email, 'x', '테스트', DATE '2026-12-03' FROM member LIMIT 1$q$)
UNION ALL SELECT * FROM pg_temp.try('B02 등급 ''골드''로 저장',  $q$UPDATE member SET grade='골드' WHERE member_id=(SELECT min(member_id) FROM member)$q$)
UNION ALL SELECT * FROM pg_temp.try('B03 포인트 -500',            $q$UPDATE member SET point=-500 WHERE member_id=(SELECT min(member_id) FROM member)$q$)
UNION ALL SELECT * FROM pg_temp.try('B04 카테고리 순환(대분류의 부모를 자식으로)', $q$UPDATE category SET parent_id=3 WHERE cat_id=2$q$)
UNION ALL SELECT * FROM pg_temp.try('B05 4단계 카테고리', $q$INSERT INTO category (cat_id,cat_name,parent_id,depth) VALUES (900,'3단계',3,1); INSERT INTO category (cat_id,cat_name,parent_id,depth) VALUES (901,'4단계',900,1)$q$)
UNION ALL SELECT * FROM pg_temp.try('B06 판매가 > 정가',          $q$UPDATE product SET sale_price=list_price+1 WHERE product_id=(SELECT min(product_id) FROM product)$q$)
UNION ALL SELECT * FROM pg_temp.try('B07 재고 -1',                $q$UPDATE product SET stock=-1 WHERE product_id=(SELECT min(product_id) FROM product)$q$)
UNION ALL SELECT * FROM pg_temp.try('B08 정률 150% 쿠폰',         $q$INSERT INTO coupon VALUES (999,'테스트','RATE',150,0,DATE '2026-01-01',DATE '2026-12-31')$q$)
UNION ALL SELECT * FROM pg_temp.try('B09 쿠폰 시작일 > 종료일',    $q$INSERT INTO coupon VALUES (998,'테스트','AMOUNT',1000,0,DATE '2026-12-31',DATE '2026-01-01')$q$)
UNION ALL SELECT * FROM pg_temp.try('B10 쓴 쿠폰을 다른 주문에 또 사용', $q$UPDATE orders SET member_coupon_id=(SELECT member_coupon_id FROM orders WHERE member_coupon_id IS NOT NULL LIMIT 1) WHERE order_id=(SELECT max(order_id) FROM orders WHERE member_coupon_id IS NULL)$q$)
UNION ALL SELECT * FROM pg_temp.try('B11 할인액 > 주문금액',      $q$UPDATE orders SET discount_amount=total_amount+1 WHERE member_coupon_id IS NOT NULL$q$)
UNION ALL SELECT * FROM pg_temp.try('B12 없는 회원의 주문',       $q$INSERT INTO orders (order_id,member_id,ordered_at,status,total_amount,ship_address) VALUES (99999,99999,now(),'주문접수',1000,'주소')$q$)
UNION ALL SELECT * FROM pg_temp.try('B13 주문 1건에 결제 2건',     $q$INSERT INTO payment (payment_id,order_id,method,amount,paid_at) SELECT 99999, order_id, '계좌이체', 1000, paid_at FROM payment LIMIT 1$q$)
UNION ALL SELECT * FROM pg_temp.try('B14 결제 시각 < 주문 시각',   $q$UPDATE payment SET paid_at = paid_at - INTERVAL '10 years' WHERE payment_id=(SELECT min(payment_id) FROM payment)$q$)
UNION ALL SELECT * FROM pg_temp.try('B15 휴대폰 결제',            $q$UPDATE payment SET method='휴대폰' WHERE payment_id=(SELECT min(payment_id) FROM payment)$q$)
UNION ALL SELECT * FROM pg_temp.try('B16 카드번호 전체 저장',      $q$UPDATE payment SET card_last4='1234-5678-9012-3456' WHERE method='카드'$q$)
UNION ALL SELECT * FROM pg_temp.try('B17 결제 안 된 주문에 배송',  $q$INSERT INTO delivery (delivery_id,order_id,courier_id,tracking_no,status) SELECT 99999, order_id, 1, 'T1', '배송준비' FROM orders o WHERE NOT EXISTS (SELECT 1 FROM payment p WHERE p.order_id=o.order_id) LIMIT 1$q$)
UNION ALL SELECT * FROM pg_temp.try('B18 운송장 번호 중복',        $q$INSERT INTO delivery (delivery_id,order_id,courier_id,tracking_no,status) SELECT 99999, p.order_id, d.courier_id, d.tracking_no, '배송준비' FROM payment p, (SELECT * FROM delivery LIMIT 1) d WHERE p.order_id NOT IN (SELECT order_id FROM delivery) LIMIT 1$q$)
UNION ALL SELECT * FROM pg_temp.try('B19 도착일 < 출고일',         $q$UPDATE delivery SET arrived_at = shipped_at - 1 WHERE shipped_at IS NOT NULL AND arrived_at IS NOT NULL$q$)
UNION ALL SELECT * FROM pg_temp.try('B20 평점 6점',               $q$UPDATE review SET rating=6 WHERE review_id=(SELECT min(review_id) FROM review)$q$)
UNION ALL SELECT * FROM pg_temp.try('B21 사지 않은 상품에 리뷰',    $q$INSERT INTO review (review_id,order_item_id,member_id,product_id,rating,written_at) SELECT 99999, i.order_item_id, o.member_id, i.product_id, 5, DATE '2026-12-03' FROM order_item i JOIN orders o USING (order_id) WHERE o.status NOT IN ('배송완료','구매확정') LIMIT 1$q$)
UNION ALL SELECT * FROM pg_temp.try('B22 같은 주문상품에 리뷰 2번', $q$INSERT INTO review (review_id,order_item_id,member_id,product_id,rating,written_at) SELECT 99999, order_item_id, member_id, product_id, 5, written_at FROM review LIMIT 1$q$)
UNION ALL SELECT * FROM pg_temp.try('B23 장바구니 같은 상품 한 줄 더', $q$INSERT INTO cart SELECT member_id, product_id, 1, added_at FROM cart LIMIT 1$q$)
UNION ALL SELECT * FROM pg_temp.try('B24 장바구니 수량 0',         $q$UPDATE cart SET qty=0 WHERE (member_id, product_id) IN (SELECT member_id, product_id FROM cart LIMIT 1)$q$);
