# 4. 필수 조회 리포트 R1~R7 (techmarket_new)

## 사용한 기준 (팀원 간 결과를 맞추기 위한 약속)

| 항목 | 기준 |
|---|---|
| 기준일 | **2026-12-03** (CURRENT_DATE 대신 고정) |
| 매출 | 결제 성공 1건/주문의 금액 = 주문 총액 − 쿠폰 할인 (결제월 기준) |
| 취소·환불 차감 | 취소·반품 주문의 결제 금액을 **환불한 달**에서 차감 |
| R2 상품 매출 | 결제된 주문 중 취소·반품 제외, 주문 시점 단가 × 수량 |
| R3 등급 기준 | 최근 1년(2025-12-03~2026-12-03) **구매확정** 주문의 결제금액 합계 · BRONZE < 30만 ≤ SILVER < 100만 ≤ GOLD < 300만 ≤ VIP |
| R4 객단가 | 쿠폰을 사용한 결제 주문의 평균 결제금액 |
| R5 소요일 | 배송완료 건의 도착일 − 결제일 |
| R7 미구매 | 담은 날 이후 같은 회원이 그 상품을 주문하지 않음(취소 제외) |

> 리포트는 정제된 새 스키마 기준입니다. 보류된 주문(결제 기록 없음 등)은 매출에 포함되지 않습니다.

## R1. 월별 매출(결제완료 기준, 취소·환불 차감)과 전월 대비 증감률

| 월 | 결제금액 | 환불금액 | 순매출 | 전월대비(%) |
|---|---|---|---|---|
| 2024-01 | 102,130,000 | 29,691,500 | 72,438,500 | - |
| 2024-02 | 98,377,900 | 19,880,200 | 78,497,700 | 8.4 |
| 2024-03 | 88,284,200 | 12,948,800 | 75,335,400 | -4.0 |
| 2024-04 | 108,621,400 | 21,199,400 | 87,422,000 | 16.0 |
| 2024-05 | 63,623,800 | 19,817,400 | 43,806,400 | -49.9 |
| 2024-06 | 49,332,250 | 376,000 | 48,956,250 | 11.8 |
| 2024-07 | 63,303,200 | 7,918,000 | 55,385,200 | 13.1 |
| 2024-08 | 98,312,800 | 20,979,300 | 77,333,500 | 39.6 |
| 2024-09 | 50,750,400 | 7,257,800 | 43,492,600 | -43.8 |
| 2024-10 | 98,508,800 | 42,907,500 | 55,601,300 | 27.8 |
| 2024-11 | 90,807,100 | 5,926,000 | 84,881,100 | 52.7 |
| 2024-12 | 57,351,200 | 4,081,000 | 53,270,200 | -37.2 |
| 2025-01 | 73,937,500 | 4,442,800 | 69,494,700 | 30.5 |
| 2025-02 | 60,035,100 | 1,158,900 | 58,876,200 | -15.3 |
| 2025-03 | 80,931,700 | 17,794,900 | 63,136,800 | 7.2 |
| 2025-04 | 110,546,800 | 28,913,800 | 81,633,000 | 29.3 |
| 2025-05 | 92,633,000 | 9,713,000 | 82,920,000 | 1.6 |
| 2025-06 | 82,801,500 | 24,141,800 | 58,659,700 | -29.3 |
| 2025-07 | 63,785,800 | 7,840,600 | 55,945,200 | -4.6 |
| 2025-08 | 69,472,400 | 10,292,800 | 59,179,600 | 5.8 |
| 2025-09 | 61,036,500 | 18,436,000 | 42,600,500 | -28.0 |
| 2025-10 | 66,691,100 | 28,659,700 | 38,031,400 | -10.7 |
| 2025-11 | 83,702,600 | 16,742,000 | 66,960,600 | 76.1 |
| 2025-12 | 58,719,100 | 6,407,800 | 52,311,300 | -21.9 |
| 2026-01 | 85,278,100 | 18,684,500 | 66,593,600 | 27.3 |
| 2026-02 | 54,493,300 | 19,305,600 | 35,187,700 | -47.2 |
| 2026-03 | 87,307,100 | 6,534,000 | 80,773,100 | 129.5 |
| 2026-04 | 89,583,400 | 19,293,300 | 70,290,100 | -13.0 |
| 2026-05 | 69,660,100 | 14,577,900 | 55,082,200 | -21.6 |
| 2026-06 | 111,070,400 | 9,661,600 | 101,408,800 | 84.1 |
| 2026-07 | 100,937,700 | 5,385,700 | 95,552,000 | -5.8 |
| 2026-08 | 65,949,600 | 22,646,700 | 43,302,900 | -54.7 |
| 2026-09 | 79,812,200 | 23,835,200 | 55,977,000 | 29.3 |
| 2026-10 | 77,465,000 | 19,586,400 | 57,878,600 | 3.4 |
| 2026-11 | 74,888,400 | 18,012,900 | 56,875,500 | -1.7 |

<details><summary>SQL</summary>

```sql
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
```

</details>

## R2. 카테고리(대분류)별 매출 TOP 5 상품  (결제된 주문 중 취소·반품 제외, 매출 = 주문 시점 단가 × 수량)

| 대분류 | 순위 | 상품번호 | 상품 | 판매수량 | 매출 |
|---|---|---|---|---|---|
| 기타 | 1 | 130 | 전기포트 2024 | 31 | 18,569,000 |
| 기타 | 2 | 19 | 게이밍 마우스 화이트 | 17 | 10,223,000 |
| 기타 | 3 | 102 | 등산화 프로 | 28 | 7,258,000 |
| 기타 | 4 | 240 | 무선 이어폰 2024 | 14 | 3,626,000 |
| 기타 | 5 | 212 | 27인치 QHD 모니터 프로 | 19 | 961,000 |
| 도서 | 1 | 59 | 이것이 자바다 화이트 | 30 | 56,700,000 |
| 도서 | 2 | 211 | SQL 첫걸음 화이트 | 19 | 35,910,000 |
| 도서 | 3 | 146 | 이것이 자바다 프로 | 16 | 30,240,000 |
| 도서 | 4 | 173 | 이것이 자바다 프로 | 17 | 21,960,000 |
| 도서 | 5 | 222 | 이것이 자바다 화이트 | 16 | 9,584,000 |
| 디지털 | 1 | 273 | 견과류 세트 블랙 | 32 | 60,480,000 |
| 디지털 | 2 | 216 | 원터치 텐트 라이트 | 30 | 56,700,000 |
| 디지털 | 3 | 285 | 게이밍 마우스 2025 | 28 | 52,920,000 |
| 디지털 | 4 | 191 | 무선 키보드 화이트 | 22 | 41,560,000 |
| 디지털 | 5 | 208 | 갤럭시 Z플립6 블랙 | 31 | 40,030,000 |
| 생활 | 1 | 32 | 로봇청소기 2025 | 21 | 39,693,000 |
| 생활 | 2 | 119 | 로봇청소기 화이트 | 24 | 30,960,000 |
| 생활 | 3 | 143 | 커피머신 프로 | 21 | 27,090,000 |
| 생활 | 4 | 225 | 에어프라이어 화이트 | 18 | 23,223,000 |
| 생활 | 5 | 104 | 무선청소기 블랙 | 12 | 22,680,000 |
| 스포츠 | 1 | 106 | 랜턴 프로 | 22 | 28,380,000 |
| 스포츠 | 2 | 271 | 캠핑의자 2024 | 22 | 28,380,000 |
| 스포츠 | 3 | 77 | 랜턴 2024 | 11 | 20,790,000 |
| 스포츠 | 4 | 124 | 원터치 텐트 | 24 | 6,216,000 |
| 스포츠 | 5 | 133 | 랜턴 프로 | 20 | 5,180,000 |
| 식품 | 1 | 252 | 단백질바 12입 프로 | 27 | 34,830,000 |
| 식품 | 2 | 259 | 단백질바 12입 | 12 | 22,686,000 |
| 식품 | 3 | 277 | 견과류 세트 라이트 | 12 | 22,680,000 |
| 식품 | 4 | 55 | 단백질바 12입 블랙 | 17 | 21,930,000 |
| 식품 | 5 | 227 | 단백질바 12입 프로 | 10 | 18,900,000 |
| 패션 | 1 | 280 | 스니커즈 2025 | 38 | 71,820,000 |
| 패션 | 2 | 23 | 러닝화 | 25 | 47,250,000 |
| 패션 | 3 | 171 | 니트 프로 | 25 | 47,250,000 |
| 패션 | 4 | 35 | 맨투맨 | 19 | 35,919,000 |
| 패션 | 5 | 131 | 니트 화이트 | 19 | 35,910,000 |

<details><summary>SQL</summary>

```sql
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
```

</details>

## R3. 회원 등급 재산정 — 현재 등급과 규칙상 등급이 다른 회원 (활동 회원만)

규칙과 등급이 다른 활동 회원 **214명**. 구매확정 주문이 적어 대부분 BRONZE로 내려갑니다 → 등급 재산정 배치가 필요합니다.

| 회원번호 | 이름 | 현재등급 | 규칙상등급 | 최근1년_구매확정금액 |
|---|---|---|---|---|
| 128 | 임하은 | BRONZE | VIP | 11,684,000 |
| 118 | 권건우 | BRONZE | VIP | 5,719,000 |
| 64 | 한주원 | SILVER | VIP | 5,447,000 |
| 295 | 최하은 | GOLD | VIP | 4,894,000 |
| 104 | 서수아 | BRONZE | VIP | 3,928,000 |
| 375 | 권현우 | BRONZE | GOLD | 2,858,600 |
| 24 | 최서윤 | BRONZE | GOLD | 2,580,000 |
| 182 | 최서연 | VIP | GOLD | 1,880,000 |
| 286 | 권다은 | VIP | GOLD | 1,797,000 |
| 413 | 한도윤 | BRONZE | SILVER | 392,000 |
| 340 | 김수아 | VIP | BRONZE | 178,000 |
| 316 | 박예준 | VIP | BRONZE | 89,000 |
| 4 | 임현우 | VIP | BRONZE | 0 |
| 5 | 권건우 | GOLD | BRONZE | 0 |
| 7 | 권하준 | GOLD | BRONZE | 0 |
| 10 | 윤주원 | GOLD | BRONZE | 0 |
| 12 | 김지민 | SILVER | BRONZE | 0 |
| 16 | 송민준 | VIP | BRONZE | 0 |
| 17 | 황유진 | VIP | BRONZE | 0 |
| 23 | 류선우 | SILVER | BRONZE | 0 |
| 25 | 홍채원 | SILVER | BRONZE | 0 |
| 26 | 정채원 | VIP | BRONZE | 0 |
| 29 | 박지호 | VIP | BRONZE | 0 |
| 31 | 장민준 | SILVER | BRONZE | 0 |
| 36 | 송하준 | GOLD | BRONZE | 0 |
| 39 | 이하준 | SILVER | BRONZE | 0 |
| 41 | 신건우 | SILVER | BRONZE | 0 |
| 43 | 최수아 | GOLD | BRONZE | 0 |
| 48 | 임지호 | GOLD | BRONZE | 0 |
| 49 | 박서윤 | VIP | BRONZE | 0 |
| 51 | 홍채원 | GOLD | BRONZE | 0 |
| 54 | 한다은 | VIP | BRONZE | 0 |
| 55 | 조수아 | VIP | BRONZE | 0 |
| 56 | 장건우 | GOLD | BRONZE | 0 |
| 57 | 임채원 | SILVER | BRONZE | 0 |
| 62 | 최도윤 | GOLD | BRONZE | 0 |
| 65 | 권도윤 | GOLD | BRONZE | 0 |
| 66 | 송선우 | GOLD | BRONZE | 0 |
| 68 | 홍유진 | SILVER | BRONZE | 0 |
| 69 | 황유진 | GOLD | BRONZE | 0 |

> 외 174건 (전체는 `4_reports.sql` 실행 결과 참고)

<details><summary>SQL</summary>

```sql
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
```

</details>

## R4. 쿠폰별 사용 건수, 총 할인액, 쿠폰 사용 주문의 평균 객단가 (결제된 주문 기준, 객단가 = 결제금액)

쿠폰 근거가 확인된 주문은 **7건**뿐입니다. 원본에서 쿠폰을 쓴 주문 789건 중 대부분이 없는 쿠폰·기간 밖·최소금액 미달이었습니다(근거 없는 할인 308건 0원 처리, 나머지는 주문 자체가 보류).

| 쿠폰번호 | 쿠폰명 | 할인 | 사용건수 | 총할인액 | 평균객단가 |
|---|---|---|---|---|---|
| 46 | 앱설치 쿠폰 46 | 10% | 2 | 1,142,200 | 5,139,900 |
| 44 | VIP전용 쿠폰 44 | 10% | 1 | 586,600 | 5,279,400 |
| 33 | 앱설치 쿠폰 33 | 15% | 1 | 327,600 | 1,856,400 |
| 4 | 신규가입 쿠폰 4 | 50% | 1 | 74,000 | 74,000 |
| 41 | 블랙프라이데이 쿠폰 41 | 5% | 1 | 59,900 | 1,138,100 |
| 10 | 재구매 쿠폰 10 | 15% | 1 | 48,750 | 276,250 |

<details><summary>SQL</summary>

```sql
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
```

</details>

## R5. 평균 배송 소요일(결제 → 도착) 택배사별 비교 (배송완료 건)

| 택배사 | 배송완료건수 | 평균소요일 | 최소 | 최대 |
|---|---|---|---|---|
| 우체국 | 43 | 3.70 | 2 | 7 |
| 로젠 | 43 | 3.74 | 1 | 7 |
| 쿠팡 | 49 | 3.90 | 1 | 6 |
| CJ대한통운 | 109 | 4.06 | 1 | 7 |
| 한진택배 | 48 | 4.06 | 1 | 7 |
| 롯데택배 | 34 | 4.24 | 2 | 7 |

<details><summary>SQL</summary>

```sql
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
```

</details>

## R6. 평점 4.5 이상 + 리뷰 10개 이상 상품

조건(평점 4.5 이상 + 리뷰 10개 이상)을 만족하는 상품은 **0개**입니다. 구매 근거가 확인된 리뷰가 59건뿐이라 상품당 리뷰가 최대 2개입니다. 참고로 리뷰가 많은 상품 TOP 5를 함께 넣었습니다.

| 상품번호 | 상품 | 리뷰수 | 평균평점 |
|---|---|---|---|

<details><summary>SQL</summary>

```sql
-- R6. 평점 4.5 이상 + 리뷰 10개 이상 상품
SELECT pr.product_id AS 상품번호, pr.product_name AS 상품, count(*) AS 리뷰수, round(avg(r.rating), 2) AS 평균평점
FROM review r JOIN product pr USING (product_id)
GROUP BY pr.product_id, pr.product_name
HAVING avg(r.rating) >= 4.5 AND count(*) >= 10
ORDER BY 평균평점 DESC, 리뷰수 DESC;
```

</details>

## R6-참고. 조건을 만족하는 상품이 없을 때: 리뷰가 가장 많은 상품 TOP 5 (현황 파악용)

| 상품번호 | 상품 | 리뷰수 | 평균평점 |
|---|---|---|---|
| 202 | 클린 코드 블랙 | 2 | 2.50 |
| 173 | 이것이 자바다 프로 | 2 | 2.50 |
| 289 | 무선청소기 | 2 | 2.00 |
| 31 | 로봇청소기 프로 | 1 | 5.00 |
| 146 | 이것이 자바다 프로 | 1 | 5.00 |

<details><summary>SQL</summary>

```sql
-- R6-참고. 조건을 만족하는 상품이 없을 때: 리뷰가 가장 많은 상품 TOP 5 (현황 파악용)
SELECT pr.product_id AS 상품번호, pr.product_name AS 상품, count(*) AS 리뷰수, round(avg(r.rating), 2) AS 평균평점
FROM review r JOIN product pr USING (product_id)
GROUP BY pr.product_id, pr.product_name
ORDER BY 리뷰수 DESC, 평균평점 DESC LIMIT 5;
```

</details>

## R7. 장바구니에 7일 이상 담겨 있지만 구매하지 않은 상품 TOP 10

| 상품번호 | 상품 | 담아둔회원수 | 담긴수량 | 평균방치일수 |
|---|---|---|---|---|
| 253 | 니트 화이트 | 8 | 30 | 286 |
| 18 | 씽크패드 X1 | 8 | 24 | 271 |
| 297 | 스니커즈 2024 | 8 | 24 | 271 |
| 300 | 스니커즈 화이트 | 8 | 19 | 175 |
| 164 | 로봇청소기 화이트 | 7 | 27 | 257 |
| 295 | 러닝화 | 7 | 24 | 258 |
| 228 | 씽크패드 X1 화이트 | 7 | 22 | 236 |
| 150 | 27인치 QHD 모니터 블랙 | 6 | 26 | 165 |
| 293 | 27인치 QHD 모니터 2025 | 6 | 21 | 196 |
| 223 | 무선 이어폰 2024 | 6 | 19 | 254 |

<details><summary>SQL</summary>

```sql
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
```

</details>
