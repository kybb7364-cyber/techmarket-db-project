-- ============================================================
-- 필수 조회 리포트 R1~R7 (새 스키마 techmarket_new, SELECT만)
-- [공통 기준]
--   · 기준일: 2026-12-03 (팀원 간 결과를 맞추기 위해 CURRENT_DATE 대신 고정)
--   · 매출: payment(결제 성공 1건/주문)의 금액 = 주문 총액 − 쿠폰 할인
--   · 취소·반품: refund 테이블의 환불 금액을 환불한 달에서 차감
--   · 등급 기준(최근 1년 구매확정 금액): BRONZE < 30만 ≤ SILVER < 100만 ≤ GOLD < 300만 ≤ VIP
-- ============================================================
SET search_path TO techmarket_new;

-- R1. 월별 매출(결제완료 기준, 취소·환불 차감)과 전월 대비 증감률
WITH months AS (
  SELECT generate_series(date_trunc('month', (SELECT min(paid_at) FROM payment)),
                         date_trunc('month', (SELECT max(paid_at) FROM payment)), INTERVAL '1 month')::date AS m   -- 데이터가 있는 마지막 달까지
), paid AS (
  SELECT date_trunc('month', paid_at)::date AS m, sum(amount) AS gross FROM payment GROUP BY 1
), refunded AS (
  SELECT date_trunc('month', refunded_at)::date AS m, sum(amount) AS refund FROM refund GROUP BY 1
), monthly AS (
  SELECT to_char(months.m, 'YYYY-MM') AS 월,
         coalesce(gross, 0)  AS 결제금액,
         coalesce(refund, 0) AS 환불금액,
         coalesce(gross, 0) - coalesce(refund, 0) AS 순매출
  FROM months LEFT JOIN paid USING (m) LEFT JOIN refunded USING (m)
)
SELECT 월, 결제금액, 환불금액, 순매출,
       round(100.0 * (순매출 - lag(순매출) OVER (ORDER BY 월)) / NULLIF(lag(순매출) OVER (ORDER BY 월), 0), 1) AS "전월대비(%)"
FROM monthly ORDER BY 월;

-- R2. 카테고리(대분류)별 매출 TOP 5 상품  (결제된 주문 중 취소·반품 제외, 매출 = 주문 시점 단가 × 수량)
WITH RECURSIVE top_cat AS (
  SELECT cat_id, cat_id AS top_id FROM category WHERE parent_id IS NULL
  UNION ALL
  SELECT c.cat_id, t.top_id FROM category c JOIN top_cat t ON c.parent_id = t.cat_id
), sales AS (
  SELECT tc.top_id, i.product_id, sum(i.unit_price::bigint * i.qty) AS revenue, sum(i.qty) AS qty
  FROM order_item i
  JOIN orders o  USING (order_id)
  JOIN payment p USING (order_id)
  JOIN product pr ON pr.product_id = i.product_id
  JOIN top_cat tc ON tc.cat_id = pr.cat_id
  WHERE o.status NOT IN ('취소','반품')
  GROUP BY tc.top_id, i.product_id
), ranked AS (
  SELECT s.*, row_number() OVER (PARTITION BY top_id ORDER BY revenue DESC, product_id) AS rk FROM sales s
)
SELECT c.cat_name AS 대분류, r.rk AS 순위, r.product_id AS 상품번호, pr.product_name AS 상품, r.qty AS 판매수량, r.revenue AS 매출
FROM ranked r JOIN category c ON c.cat_id = r.top_id JOIN product pr USING (product_id)
WHERE r.rk <= 5
ORDER BY c.cat_name, r.rk;

-- R3. 회원 등급 재산정 — 현재 등급과 규칙상 등급이 다른 회원 (활동 회원만)
WITH confirmed AS (
  SELECT o.member_id, sum(p.amount) AS amount_1y
  FROM orders o JOIN payment p USING (order_id)
  WHERE o.status = '구매확정'
    AND o.ordered_at >= DATE '2026-12-03' - INTERVAL '1 year' AND o.ordered_at < DATE '2026-12-04'
  GROUP BY o.member_id
), regraded AS (
  SELECT m.member_id, m.name, m.grade AS 현재등급, coalesce(c.amount_1y, 0) AS 최근1년_구매확정금액,
         CASE WHEN coalesce(c.amount_1y,0) >= 3000000 THEN 'VIP'
              WHEN coalesce(c.amount_1y,0) >= 1000000 THEN 'GOLD'
              WHEN coalesce(c.amount_1y,0) >=  300000 THEN 'SILVER'
              ELSE 'BRONZE' END AS 규칙상등급
  FROM member m LEFT JOIN confirmed c USING (member_id)
  WHERE m.status = 'ACTIVE'
)
SELECT member_id AS 회원번호, name AS 이름, 현재등급, 규칙상등급, 최근1년_구매확정금액
FROM regraded WHERE 현재등급 <> 규칙상등급
ORDER BY 최근1년_구매확정금액 DESC, member_id;

-- R4. 쿠폰별 사용 건수, 총 할인액, 쿠폰 사용 주문의 평균 객단가 (결제된 주문 기준, 객단가 = 결제금액)
SELECT c.coupon_id AS 쿠폰번호, c.coupon_name AS 쿠폰명,
       CASE c.discount_type WHEN 'RATE' THEN c.discount_value || '%' ELSE to_char(c.discount_value, 'FM999,999') || '원' END AS 할인,
       count(*)                      AS 사용건수,
       sum(o.discount_amount)        AS 총할인액,
       round(avg(p.amount))          AS 평균객단가
FROM orders o
JOIN member_coupon mc ON mc.issue_id = o.member_coupon_id
JOIN coupon c USING (coupon_id)
JOIN payment p USING (order_id)
GROUP BY c.coupon_id, c.coupon_name, c.discount_type, c.discount_value
ORDER BY 사용건수 DESC, 총할인액 DESC;

-- R5. 평균 배송 소요일(결제 → 도착) 택배사별 비교 (배송완료 건)
SELECT cr.courier_name AS 택배사,
       count(*)                                        AS 배송완료건수,
       round(avg(d.arrived_at - p.paid_at::date), 2)   AS 평균소요일,
       min(d.arrived_at - p.paid_at::date)             AS 최소,
       max(d.arrived_at - p.paid_at::date)             AS 최대
FROM delivery d JOIN courier cr USING (courier_id) JOIN payment p USING (order_id)
WHERE d.status = '배송완료'
GROUP BY cr.courier_name
ORDER BY 평균소요일;

-- R6. 평점 4.5 이상 + 리뷰 10개 이상 상품
SELECT pr.product_id AS 상품번호, pr.product_name AS 상품, count(*) AS 리뷰수, round(avg(r.rating), 2) AS 평균평점
FROM review r JOIN product pr USING (product_id)
GROUP BY pr.product_id, pr.product_name
HAVING avg(r.rating) >= 4.5 AND count(*) >= 10
ORDER BY 평균평점 DESC, 리뷰수 DESC;

-- R6-참고. 조건을 만족하는 상품이 없을 때: 리뷰가 가장 많은 상품 TOP 5 (현황 파악용)
SELECT pr.product_id AS 상품번호, pr.product_name AS 상품, count(*) AS 리뷰수, round(avg(r.rating), 2) AS 평균평점
FROM review r JOIN product pr USING (product_id)
GROUP BY pr.product_id, pr.product_name
ORDER BY 리뷰수 DESC, 평균평점 DESC LIMIT 5;

-- R7. 장바구니에 7일 이상 담겨 있지만 구매하지 않은 상품 TOP 10
--     (담은 날 이후 같은 회원이 그 상품을 주문하지 않은 경우만, 회원 수 → 수량 순)
SELECT pr.product_id AS 상품번호, pr.product_name AS 상품,
       count(*)      AS 담아둔회원수,
       sum(c.qty)    AS 담긴수량,
       round(avg(DATE '2026-12-03' - c.added_at)) AS 평균방치일수
FROM cart c JOIN product pr USING (product_id)
WHERE c.added_at <= DATE '2026-12-03' - 7
  AND NOT EXISTS (SELECT 1 FROM orders o JOIN order_item i USING (order_id)
                  WHERE o.member_id = c.member_id AND i.product_id = c.product_id
                    AND o.ordered_at >= c.added_at AND o.status NOT IN ('취소'))
GROUP BY pr.product_id, pr.product_name
ORDER BY 담아둔회원수 DESC, 담긴수량 DESC, pr.product_id
LIMIT 10;
