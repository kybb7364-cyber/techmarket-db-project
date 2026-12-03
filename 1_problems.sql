-- 기존 DB(techmarket) 문제점 근거 쿼리 — 모두 SELECT만 (원본 수정 없음)
-- 일부 쿼리는 날짜 해석에 techmarket_new.util_ts() 함수를 사용 (3_migrate.sql에서 생성)
SET search_path TO techmarket;

-- P01 [공통] PK가 없는 테이블  → 7건
SELECT count(*) FROM information_schema.tables t WHERE t.table_schema='techmarket' AND NOT EXISTS (SELECT 1 FROM information_schema.table_constraints c WHERE c.table_schema='techmarket' AND c.table_name=t.table_name AND c.constraint_type='PRIMARY KEY');

-- P02 [공통] FK가 하나도 없음  → 10건
SELECT 10 - count(*) FROM information_schema.table_constraints WHERE table_schema='techmarket' AND constraint_type='FOREIGN KEY';

-- P03 [공통] 날짜를 문자열로 저장(형식 8가지 혼재)  → 1555건
SELECT count(*) FROM orders WHERE order_date !~ '^\d{4}-\d{2}-\d{2}';

-- P04 [회원] 이메일 중복  → 66건
SELECT count(*) FROM member m WHERE (SELECT count(*) FROM member x WHERE x.email=m.email) > 1;

-- P05 [회원] 이메일 형식 오류(@ 없음)  → 6건
SELECT count(*) FROM member WHERE email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$';

-- P06 [회원] 비밀번호 원문 저장  → 500건
SELECT count(*) FROM member WHERE password IS NOT NULL;

-- P07 [회원] 등급 표기 혼재(VIP·vip·Gold·골드·실버·일반·빈칸 등)  → 318건
SELECT count(*) FROM member WHERE grade IS NULL OR grade NOT IN ('BRONZE','SILVER','GOLD','VIP');

-- P08 [회원] 포인트가 문자열('1889P', '35,905')  → 184건
SELECT count(*) FROM member WHERE point !~ '^-?[0-9]+$';

-- P09 [회원] 포인트 음수(-500)  → 107건
SELECT count(*) FROM member WHERE point LIKE '-%';

-- P10 [회원] 쿠폰 목록을 한 칸에 여러 개('20,53')  → 318건
SELECT count(*) FROM member WHERE coupon_list LIKE '%,%';

-- P11 [회원] 탈퇴 여부 표기 혼재('1','0','Y','N',NULL)  → 5건
SELECT count(DISTINCT coalesce(is_deleted,'NULL')) FROM member;

-- P12 [회원] 전화번호를 숫자로 저장(앞자리 0 사라짐)  → 500건
SELECT count(*) FROM member WHERE phone IS NOT NULL;

-- P13 [카테고리] PK 중복(cat_id 3이 2개)  → 1건
SELECT count(*) - count(DISTINCT cat_id) FROM category;

-- P14 [카테고리] 순환 참조(3의 부모 29, 29의 부모 3)  → 2건
SELECT count(*) FROM category a JOIN category b ON a.parent_id=b.cat_id AND b.parent_id=a.cat_id;

-- P15 [카테고리] 없는 부모(99)  → 1건
SELECT count(*) FROM category c WHERE parent_id IS NOT NULL AND parent_id NOT IN (SELECT cat_id FROM category);

-- P16 [카테고리] 같은 대분류 이름 중복(가전 2개, 디지털/디지털기기)  → 3건
SELECT count(*) FROM category WHERE cat_id IN (27,28,29);

-- P17 [상품] 상품 카테고리 이름과 cat_id 불일치  → 57건
SELECT count(*) FROM product p WHERE NOT EXISTS (SELECT 1 FROM category c WHERE c.cat_id=p.cat_id AND c.cat_name=p.category);

-- P18 [상품] 정가가 문자열('1,290,000원')  → 160건
SELECT count(*) FROM product WHERE price !~ '^[0-9]+$';

-- P19 [상품] 판매가가 정가보다 큼  → 32건
SELECT count(*) FROM product WHERE sale_price > regexp_replace(price,'[^0-9]','','g')::int;

-- P20 [상품] 판매가 0 이하  → 5건
SELECT count(*) FROM product WHERE sale_price <= 0;

-- P21 [상품] 재고 음수  → 40건
SELECT count(*) FROM product WHERE stock < 0;

-- P22 [상품] 상태 표기 혼재(SALE·soldout·1·중지)  → 155건
SELECT count(*) FROM product WHERE status NOT IN ('판매중','품절','판매중지');

-- P23 [판매자] 같은 업체가 여러 이름('디지털몰'/'디지털 몰', '테크샵 ')  → 2건
SELECT count(DISTINCT seller_name) - count(DISTINCT lower(regexp_replace(seller_name,'\s','','g'))) FROM product;

-- P24 [쿠폰] PK 중복(coupon_id 24가 2개)  → 1건
SELECT count(*) - count(DISTINCT coupon_id) FROM coupon;

-- P25 [쿠폰] 할인 종류 표기 혼재(%·RATE·rate·AMT·원)  → 5건
SELECT count(DISTINCT discount_type) FROM coupon;

-- P26 [쿠폰] 정률 범위 위반(150%, 120%, -10%)  → 4건
SELECT count(*) FROM coupon WHERE upper(discount_type) IN ('%','RATE') AND discount_rate NOT BETWEEN 1 AND 100;

-- P27 [쿠폰] 시작일이 종료일보다 늦음  → 7건
SELECT count(*) FROM coupon WHERE techmarket_new.util_ts(start_date) > techmarket_new.util_ts(end_date);

-- P28 [장바구니] 같은 회원·상품이 여러 줄  → 156건
SELECT count(*) FROM (SELECT member_id, product_id FROM cart GROUP BY 1,2 HAVING count(*)>1) x;

-- P29 [장바구니] 수량 0 이하  → 34건
SELECT count(*) FROM cart WHERE qty <= 0;

-- P30 [장바구니] 없는 회원·상품  → 45건
SELECT count(*) FROM cart c WHERE member_id NOT IN (SELECT member_id FROM member) OR product_id NOT IN (SELECT product_id FROM product);

-- P31 [주문] 주문번호 중복  → 3건
SELECT count(*) - count(DISTINCT order_id) FROM orders;

-- P32 [주문] 없는 회원의 주문(고아 데이터)  → 218건
SELECT count(*) FROM orders WHERE member_id NOT IN (SELECT member_id FROM member);

-- P33 [주문] 회원 이름·전화를 주문마다 복사 저장(이름 불일치)  → 219건
SELECT count(*) FROM orders o JOIN member m USING(member_id) WHERE o.member_name <> m.name;

-- P34 [주문] 주문 총액 ≠ 주문상품 합계  → 453건
SELECT count(*) FROM orders o JOIN (SELECT order_id, sum(subtotal) s FROM order_detail GROUP BY 1) d USING(order_id) WHERE o.total_price <> d.s;

-- P35 [주문] 할인액이 주문금액보다 큼  → 206건
SELECT count(*) FROM orders WHERE discount > total_price;

-- P36 [주문] 없는 쿠폰을 쓴 주문  → 163건
SELECT count(*) FROM orders WHERE coupon_id IS NOT NULL AND coupon_id NOT IN (SELECT coupon_id FROM coupon);

-- P37 [주문] 상태 표기 혼재(PAID·DONE·SHIPPING·3·5 등 12가지)  → 12건
SELECT count(DISTINCT status) FROM orders;

-- P38 [주문] 결제 완료 기록이 없는데 결제완료 이후 상태(배송완료 등)  → 1244건
SELECT count(*) FROM orders o WHERE status NOT IN ('주문완료','취소') AND NOT EXISTS (SELECT 1 FROM payment p WHERE p.order_id=o.order_id AND p.pay_status IN ('완료','SUCCESS','Y'));

-- P39 [주문상품] 없는 상품  → 590건
SELECT count(*) FROM order_detail WHERE product_id NOT IN (SELECT product_id FROM product);

-- P40 [주문상품] 수량 0 이하  → 395건
SELECT count(*) FROM order_detail WHERE qty <= 0;

-- P41 [주문상품] 비정상 수량 999  → 149건
SELECT count(*) FROM order_detail WHERE qty >= 999;

-- P42 [주문상품] subtotal ≠ 단가 × 수량  → 889건
SELECT count(*) FROM order_detail WHERE subtotal <> price*qty;

-- P43 [결제] 주문 1건에 결제 여러 건  → 265건
SELECT count(*) FROM (SELECT order_id FROM payment GROUP BY 1 HAVING count(*)>1) x;

-- P44 [결제] 결제번호 중복  → 40건
SELECT count(*) - count(DISTINCT pay_id) FROM payment;

-- P45 [결제] 카드번호 전체 저장  → 1176건
SELECT count(*) FROM payment WHERE card_no ~ '^\d{4}-\d{4}-\d{4}-\d{4}$';

-- P46 [결제] 결제 금액 0 이하  → 325건
SELECT count(*) FROM payment WHERE amount <= 0;

-- P47 [결제] 규칙에 없는 결제수단(휴대폰) + 표기 혼재(CARD·card·kakaopay)  → 1527건
SELECT count(*) FROM payment WHERE pay_method NOT IN ('카드','계좌이체','카카오페이','네이버페이','토스');

-- P48 [결제] 결제 시각이 주문 시각보다 이름  → 222건
SELECT count(*) FROM payment p JOIN orders o USING(order_id) WHERE techmarket_new.util_ts(p.pay_date) < techmarket_new.util_ts(o.order_date);

-- P49 [결제] 없는 주문의 결제  → 122건
SELECT count(*) FROM payment WHERE order_id NOT IN (SELECT order_id FROM orders);

-- P50 [배송] 주문 1건에 배송 여러 건  → 121건
SELECT count(*) FROM (SELECT order_id FROM delivery GROUP BY 1 HAVING count(*)>1) x;

-- P51 [배송] 택배사 표기 혼재(CJ / CJ대한통운)  → 389건
SELECT count(*) FROM delivery WHERE courier = 'CJ';

-- P52 [배송] 운송장 번호 중복(같은 택배사)  → 27건
SELECT count(*) FROM (SELECT courier, tracking_no FROM delivery GROUP BY 1,2 HAVING count(*)>1) x;

-- P53 [배송] 도착일이 출고일보다 이름  → 186건
SELECT count(*) FROM delivery WHERE techmarket_new.util_ts(arrive_date) < techmarket_new.util_ts(ship_date);

-- P54 [배송] 출고일이 결제일보다 이름  → 237건
SELECT count(*) FROM delivery d WHERE techmarket_new.util_ts(ship_date)::date < (SELECT min(techmarket_new.util_ts(pay_date))::date FROM payment p WHERE p.order_id=d.order_id);

-- P55 [배송] 없는 주문의 배송  → 83건
SELECT count(*) FROM delivery WHERE order_id NOT IN (SELECT order_id FROM orders);

-- P56 [리뷰] 평점 범위 위반(-1, 0, 6~10)  → 232건
SELECT count(*) FROM review WHERE rating NOT BETWEEN 1 AND 5;

-- P57 [리뷰] 같은 회원·상품 리뷰 여러 개  → 82건
SELECT count(*) FROM (SELECT member_id, product_id FROM review GROUP BY 1,2 HAVING count(*)>1) x;

-- P58 [리뷰] 구매·배송완료 근거가 없는 리뷰  → 1184건
SELECT count(*) FROM review r WHERE NOT EXISTS (SELECT 1 FROM order_detail d JOIN orders o USING(order_id) WHERE o.member_id=r.member_id AND d.product_id=r.product_id AND o.status IN ('배송완료','5','DONE'));

-- P59 [리뷰] 탈퇴 회원의 리뷰  → 367건
SELECT count(*) FROM review r JOIN member m USING(member_id) WHERE m.is_deleted IN ('1','Y');

-- P60 [리뷰] 없는 회원·상품의 리뷰  → 231건
SELECT count(*) FROM review WHERE member_id NOT IN (SELECT member_id FROM member) OR product_id NOT IN (SELECT product_id FROM product);
