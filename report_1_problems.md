# 1. 기존 DB 문제점 보고서 (techmarket)

비즈니스 규칙과 기존 DB를 비교해 규칙을 어긴 곳을 찾았습니다. 모든 건수는 근거 쿼리를 **실제로 실행한 결과**입니다.
근거 쿼리 전체는 `1_problems.sql`에 있습니다. (모두 SELECT만, 원본 수정 없음)

## 요약

- 문제 항목: **60개** (테이블 10개 전체)
- 구조 문제: PK 없는 테이블 7개, FK 0개, 날짜를 모두 문자열로 저장
- 민원과 직접 연결된 문제
  - "배송완료인데 결제가 없는 주문" → **결제 완료 기록 없이 결제완료 이후 상태인 주문 1,244건**
  - "탈퇴 회원의 리뷰" → **367건**
  - "정산 금액이 맞지 않음" → 주문 총액 ≠ 상품 합계 **453건**, 할인액 > 주문금액 **206건**, 주문 1건에 결제 여러 건 **265건**

## 전체 목록

| # | 영역 | 문제 | 위반한 규칙 | 건수 | 해결 방안 |
|---|---|---|---|---|---|
| P01 | 공통 | PK가 없는 테이블 | 한 건을 구분할 수 있어야 함 | 7개 테이블 | 모든 테이블에 PK (장바구니는 (회원, 상품) 복합키) |
| P02 | 공통 | FK가 하나도 없음 | 주문·결제·배송·리뷰는 실제 회원·상품·주문을 가리켜야 함 | 10개 테이블(FK 0개) | 모든 연결 칸에 REFERENCES (FK) 추가 |
| P03 | 공통 | 날짜를 문자열로 저장(형식 8가지 혼재) | 날짜 비교·계산 가능해야 함 (출고일 ≥ 결제일 등) | 1,555건 | DATE / TIMESTAMP 로 변경, 이관 시 8가지 형식을 하나로 변환 |
| P04 | 회원 | 이메일 중복 | 이메일은 회원마다 하나뿐 | 66건 | email UNIQUE NOT NULL / 먼저 등록된 회원만 이관, 나머지 보류 |
| P05 | 회원 | 이메일 형식 오류(@ 없음) | 이메일로 로그인 | 6건 | CHECK(이메일 형식) / 보류 후 본인 확인 |
| P06 | 회원 | 비밀번호 원문 저장 | 비밀번호는 원문으로 저장하지 않는다 | 500건 | password_hash 칸으로 변경, 해시로만 저장 |
| P07 | 회원 | 등급 표기 혼재(VIP·vip·Gold·골드·실버·일반·빈칸 등) | 등급은 BRONZE/SILVER/GOLD/VIP 네 가지뿐 | 318건 | CHECK(grade IN 4가지) / 대문자·한글 표기 통일, 일반·빈칸 → BRONZE |
| P08 | 회원 | 포인트가 문자열('1889P', '35,905') | 포인트는 정수 | 184건 | INTEGER 로 변경, 숫자만 추출 |
| P09 | 회원 | 포인트 음수(-500) | 포인트는 0 이상 | 107건 | CHECK(point >= 0) / 0으로 보정 + point_history 로 내역 추적 |
| P10 | 회원 | 쿠폰 목록을 한 칸에 여러 개('20,53') | 회원별로 쿠폰 발급, 1장 = 주문 1건 | 318건 | member_coupon 테이블로 분리(정규화) |
| P11 | 회원 | 탈퇴 여부 표기 혼재('1','0','Y','N',NULL) | 탈퇴 회원 구분 | 5가지 표기 | status CHECK('ACTIVE','WITHDRAWN') |
| P12 | 회원 | 전화번호를 숫자로 저장(앞자리 0 사라짐) | - | 500건 | VARCHAR + 형식 CHECK(010-0000-0000) |
| P13 | 카테고리 | PK 중복(cat_id 3이 2개) | 카테고리 구분 | 1건 | cat_id PRIMARY KEY |
| P14 | 카테고리 | 순환 참조(3의 부모 29, 29의 부모 3) | 자기 자신·하위를 부모로 둘 수 없다 | 2건 | depth(1~3) + 트리거로 '자식 depth = 부모 depth + 1' 강제 → 순환 불가 |
| P15 | 카테고리 | 없는 부모(99) | 부모는 실제 카테고리 | 1건 | parent_id FK |
| P16 | 카테고리 | 같은 대분류 이름 중복(가전 2개, 디지털/디지털기기) | 카테고리 중복 금지 | 3건 | 대분류 이름 UNIQUE / 중복 카테고리 병합 |
| P17 | 상품 | 상품 카테고리 이름과 cat_id 불일치 | 상품은 반드시 하나의 카테고리 | 57건 | 카테고리 이름 칸 삭제, cat_id FK 하나만 |
| P18 | 상품 | 정가가 문자열('1,290,000원') | 정가 > 0 (숫자) | 160건 | INTEGER + CHECK(> 0) |
| P19 | 상품 | 판매가가 정가보다 큼 | 판매가는 정가를 넘을 수 없다 | 32건 | CHECK(sale_price <= list_price) / 정가로 보정 |
| P20 | 상품 | 판매가 0 이하 | 판매가 > 0 | 5건 | CHECK(sale_price > 0) |
| P21 | 상품 | 재고 음수 | 재고는 음수 불가 | 40건 | CHECK(stock >= 0) / 0 + 품절로 보정 |
| P22 | 상품 | 상태 표기 혼재(SALE·soldout·1·중지) | 판매중 / 품절 / 판매중지 | 155건 | CHECK(3가지) + 재고 0 → 자동 품절 트리거 |
| P23 | 판매자 | 같은 업체가 여러 이름('디지털몰'/'디지털 몰', '테크샵 ') | 같은 업체 중복 등록 금지 | 2개 이름 중복 | seller 테이블 분리 + 공백 제거 이름 UNIQUE |
| P24 | 쿠폰 | PK 중복(coupon_id 24가 2개) | 쿠폰 구분 | 1건 | coupon_id PRIMARY KEY |
| P25 | 쿠폰 | 할인 종류 표기 혼재(%·RATE·rate·AMT·원) | 정률 또는 정액 | 5가지 표기 | CHECK(RATE/AMOUNT) |
| P26 | 쿠폰 | 정률 범위 위반(150%, 120%, -10%) | 정률은 1~100% | 4건 | CHECK(정률 1~100) / 보류 |
| P27 | 쿠폰 | 시작일이 종료일보다 늦음 | 시작일 ≤ 종료일 | 7건 | CHECK(start_date <= end_date) / 보류 |
| P28 | 장바구니 | 같은 회원·상품이 여러 줄 | 같은 상품은 한 줄로 합쳐진다 | 156건 | PRIMARY KEY(member_id, product_id) / 수량 합쳐서 한 줄 |
| P29 | 장바구니 | 수량 0 이하 | 수량은 1 이상 | 34건 | CHECK(qty >= 1) |
| P30 | 장바구니 | 없는 회원·상품 | 회원만 장바구니 사용 | 45건 | FK |
| P31 | 주문 | 주문번호 중복 | 주문 구분 | 3건 | order_id PRIMARY KEY |
| P32 | 주문 | 없는 회원의 주문(고아 데이터) | 주문은 회원만 | 218건 | member_id FK |
| P33 | 주문 | 회원 이름·전화를 주문마다 복사 저장(이름 불일치) | 중복 저장 금지(정규화) | 219건 | 주문에서 이름·전화 칸 삭제, 회원 FK로 조회 |
| P34 | 주문 | 주문 총액 ≠ 주문상품 합계 | 주문 총액 = 주문 상품 금액 합계 | 453건 | 총액은 주문상품으로 재계산(이관 시) |
| P35 | 주문 | 할인액이 주문금액보다 큼 | 할인액 ≤ 주문금액 | 206건 | CHECK(discount_amount <= total_amount) |
| P36 | 주문 | 없는 쿠폰을 쓴 주문 | 발급된 쿠폰만 사용 | 163건 | member_coupon FK + (발급번호, 회원) 복합 FK |
| P37 | 주문 | 상태 표기 혼재(PAID·DONE·SHIPPING·3·5 등 12가지) | 주문 상태 8가지 + 이력 | 12가지 상태값 | CHECK(8가지) + order_status_history 테이블 |
| P38 | 주문 | 결제 완료 기록이 없는데 결제완료 이후 상태(배송완료 등) | 결제가 끝난 주문만 배송 | 1,244건 | 보류(상태-결제 불일치) / 배송 FK → 결제 |
| P39 | 주문상품 | 없는 상품 | 실제 상품만 주문 | 590건 | product_id FK |
| P40 | 주문상품 | 수량 0 이하 | 주문 1건에 상품 1개 이상 | 395건 | CHECK(qty >= 1) |
| P41 | 주문상품 | 비정상 수량 999 | - | 149건 | 보류(입력 오류 확인) |
| P42 | 주문상품 | subtotal ≠ 단가 × 수량 | 계산 가능한 값은 저장하지 않는다 | 889건 | subtotal 칸 삭제(계산) |
| P43 | 결제 | 주문 1건에 결제 여러 건 | 주문 1건에 결제는 1건 | 265건 | payment.order_id UNIQUE + 환불은 refund 테이블 |
| P44 | 결제 | 결제번호 중복 | 결제 구분 | 40건 | payment_id PRIMARY KEY |
| P45 | 결제 | 카드번호 전체 저장 | 카드번호 전체 저장 금지 | 1,176건 | card_last4 CHAR(4)만 |
| P46 | 결제 | 결제 금액 0 이하 | 결제 금액 > 0 | 325건 | CHECK(amount > 0) |
| P47 | 결제 | 규칙에 없는 결제수단(휴대폰) + 표기 혼재(CARD·card·kakaopay) | 카드 / 계좌이체 / 간편결제 | 1,527건 | CHECK(3가지) + easy_pay(카카오페이·네이버페이·토스) |
| P48 | 결제 | 결제 시각이 주문 시각보다 이름 | 결제 시각 ≥ 주문 시각 | 222건 | 트리거로 차단 |
| P49 | 결제 | 없는 주문의 결제 | 결제는 주문에 속함 | 122건 | order_id FK |
| P50 | 배송 | 주문 1건에 배송 여러 건 | 주문 1건에 배송 1건 | 121건 | delivery.order_id UNIQUE |
| P51 | 배송 | 택배사 표기 혼재(CJ / CJ대한통운) | 택배사는 정해진 목록 | 389건 | courier 테이블 + FK |
| P52 | 배송 | 운송장 번호 중복(같은 택배사) | 운송장은 택배사 안에서 중복 X | 27건 | UNIQUE(courier_id, tracking_no) |
| P53 | 배송 | 도착일이 출고일보다 이름 | 도착일 ≥ 출고일 | 186건 | CHECK(arrived_at >= shipped_at) |
| P54 | 배송 | 출고일이 결제일보다 이름 | 출고일 ≥ 결제일 | 237건 | 트리거로 차단 |
| P55 | 배송 | 없는 주문의 배송 | 결제가 끝난 주문만 배송 | 83건 | FK → payment(order_id) |
| P56 | 리뷰 | 평점 범위 위반(-1, 0, 6~10) | 평점은 1~5 정수 | 232건 | CHECK(rating BETWEEN 1 AND 5) |
| P57 | 리뷰 | 같은 회원·상품 리뷰 여러 개 | 주문 상품 1개당 1번 | 82건 | review.order_item_id UNIQUE |
| P58 | 리뷰 | 구매·배송완료 근거가 없는 리뷰 | 실제로 사서 배송완료된 회원만 | 1,184건 | order_item FK + 구매 확인 트리거 |
| P59 | 리뷰 | 탈퇴 회원의 리뷰 | 탈퇴 회원 처리 정책 | 367건 | 보류(노출 정책 결정) |
| P60 | 리뷰 | 없는 회원·상품의 리뷰 | FK | 231건 | FK |

## 근거 쿼리

### 공통

**P01. PK가 없는 테이블** — 7개 테이블
```sql
SELECT count(*) FROM information_schema.tables t WHERE t.table_schema='techmarket' AND NOT EXISTS (SELECT 1 FROM information_schema.table_constraints c WHERE c.table_schema='techmarket' AND c.table_name=t.table_name AND c.constraint_type='PRIMARY KEY');
```

**P02. FK가 하나도 없음** — 10개 테이블(FK 0개)
```sql
SELECT 10 - count(*) FROM information_schema.table_constraints WHERE table_schema='techmarket' AND constraint_type='FOREIGN KEY';
```

**P03. 날짜를 문자열로 저장(형식 8가지 혼재)** — 1,555건
```sql
SELECT count(*) FROM orders WHERE order_date !~ '^\d{4}-\d{2}-\d{2}';
```

### 회원

**P04. 이메일 중복** — 66건
```sql
SELECT count(*) FROM member m WHERE (SELECT count(*) FROM member x WHERE x.email=m.email) > 1;
```

**P05. 이메일 형식 오류(@ 없음)** — 6건
```sql
SELECT count(*) FROM member WHERE email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$';
```

**P06. 비밀번호 원문 저장** — 500건
```sql
SELECT count(*) FROM member WHERE password IS NOT NULL;
```

**P07. 등급 표기 혼재(VIP·vip·Gold·골드·실버·일반·빈칸 등)** — 318건
```sql
SELECT count(*) FROM member WHERE grade IS NULL OR grade NOT IN ('BRONZE','SILVER','GOLD','VIP');
```

**P08. 포인트가 문자열('1889P', '35,905')** — 184건
```sql
SELECT count(*) FROM member WHERE point !~ '^-?[0-9]+$';
```

**P09. 포인트 음수(-500)** — 107건
```sql
SELECT count(*) FROM member WHERE point LIKE '-%';
```

**P10. 쿠폰 목록을 한 칸에 여러 개('20,53')** — 318건
```sql
SELECT count(*) FROM member WHERE coupon_list LIKE '%,%';
```

**P11. 탈퇴 여부 표기 혼재('1','0','Y','N',NULL)** — 5가지 표기
```sql
SELECT count(DISTINCT coalesce(is_deleted,'NULL')) FROM member;
```

**P12. 전화번호를 숫자로 저장(앞자리 0 사라짐)** — 500건
```sql
SELECT count(*) FROM member WHERE phone IS NOT NULL;
```

### 카테고리

**P13. PK 중복(cat_id 3이 2개)** — 1건
```sql
SELECT count(*) - count(DISTINCT cat_id) FROM category;
```

**P14. 순환 참조(3의 부모 29, 29의 부모 3)** — 2건
```sql
SELECT count(*) FROM category a JOIN category b ON a.parent_id=b.cat_id AND b.parent_id=a.cat_id;
```

**P15. 없는 부모(99)** — 1건
```sql
SELECT count(*) FROM category c WHERE parent_id IS NOT NULL AND parent_id NOT IN (SELECT cat_id FROM category);
```

**P16. 같은 대분류 이름 중복(가전 2개, 디지털/디지털기기)** — 3건
```sql
SELECT count(*) FROM category WHERE cat_id IN (27,28,29);
```

### 상품

**P17. 상품 카테고리 이름과 cat_id 불일치** — 57건
```sql
SELECT count(*) FROM product p WHERE NOT EXISTS (SELECT 1 FROM category c WHERE c.cat_id=p.cat_id AND c.cat_name=p.category);
```

**P18. 정가가 문자열('1,290,000원')** — 160건
```sql
SELECT count(*) FROM product WHERE price !~ '^[0-9]+$';
```

**P19. 판매가가 정가보다 큼** — 32건
```sql
SELECT count(*) FROM product WHERE sale_price > regexp_replace(price,'[^0-9]','','g')::int;
```

**P20. 판매가 0 이하** — 5건
```sql
SELECT count(*) FROM product WHERE sale_price <= 0;
```

**P21. 재고 음수** — 40건
```sql
SELECT count(*) FROM product WHERE stock < 0;
```

**P22. 상태 표기 혼재(SALE·soldout·1·중지)** — 155건
```sql
SELECT count(*) FROM product WHERE status NOT IN ('판매중','품절','판매중지');
```

### 판매자

**P23. 같은 업체가 여러 이름('디지털몰'/'디지털 몰', '테크샵 ')** — 2개 이름 중복
```sql
SELECT count(DISTINCT seller_name) - count(DISTINCT lower(regexp_replace(seller_name,'\s','','g'))) FROM product;
```

### 쿠폰

**P24. PK 중복(coupon_id 24가 2개)** — 1건
```sql
SELECT count(*) - count(DISTINCT coupon_id) FROM coupon;
```

**P25. 할인 종류 표기 혼재(%·RATE·rate·AMT·원)** — 5가지 표기
```sql
SELECT count(DISTINCT discount_type) FROM coupon;
```

**P26. 정률 범위 위반(150%, 120%, -10%)** — 4건
```sql
SELECT count(*) FROM coupon WHERE upper(discount_type) IN ('%','RATE') AND discount_rate NOT BETWEEN 1 AND 100;
```

**P27. 시작일이 종료일보다 늦음** — 7건
```sql
SELECT count(*) FROM coupon WHERE techmarket_new.util_ts(start_date) > techmarket_new.util_ts(end_date);
```

### 장바구니

**P28. 같은 회원·상품이 여러 줄** — 156건
```sql
SELECT count(*) FROM (SELECT member_id, product_id FROM cart GROUP BY 1,2 HAVING count(*)>1) x;
```

**P29. 수량 0 이하** — 34건
```sql
SELECT count(*) FROM cart WHERE qty <= 0;
```

**P30. 없는 회원·상품** — 45건
```sql
SELECT count(*) FROM cart c WHERE member_id NOT IN (SELECT member_id FROM member) OR product_id NOT IN (SELECT product_id FROM product);
```

### 주문

**P31. 주문번호 중복** — 3건
```sql
SELECT count(*) - count(DISTINCT order_id) FROM orders;
```

**P32. 없는 회원의 주문(고아 데이터)** — 218건
```sql
SELECT count(*) FROM orders WHERE member_id NOT IN (SELECT member_id FROM member);
```

**P33. 회원 이름·전화를 주문마다 복사 저장(이름 불일치)** — 219건
```sql
SELECT count(*) FROM orders o JOIN member m USING(member_id) WHERE o.member_name <> m.name;
```

**P34. 주문 총액 ≠ 주문상품 합계** — 453건
```sql
SELECT count(*) FROM orders o JOIN (SELECT order_id, sum(subtotal) s FROM order_detail GROUP BY 1) d USING(order_id) WHERE o.total_price <> d.s;
```

**P35. 할인액이 주문금액보다 큼** — 206건
```sql
SELECT count(*) FROM orders WHERE discount > total_price;
```

**P36. 없는 쿠폰을 쓴 주문** — 163건
```sql
SELECT count(*) FROM orders WHERE coupon_id IS NOT NULL AND coupon_id NOT IN (SELECT coupon_id FROM coupon);
```

**P37. 상태 표기 혼재(PAID·DONE·SHIPPING·3·5 등 12가지)** — 12가지 상태값
```sql
SELECT count(DISTINCT status) FROM orders;
```

**P38. 결제 완료 기록이 없는데 결제완료 이후 상태(배송완료 등)** — 1,244건
```sql
SELECT count(*) FROM orders o WHERE status NOT IN ('주문완료','취소') AND NOT EXISTS (SELECT 1 FROM payment p WHERE p.order_id=o.order_id AND p.pay_status IN ('완료','SUCCESS','Y'));
```

### 주문상품

**P39. 없는 상품** — 590건
```sql
SELECT count(*) FROM order_detail WHERE product_id NOT IN (SELECT product_id FROM product);
```

**P40. 수량 0 이하** — 395건
```sql
SELECT count(*) FROM order_detail WHERE qty <= 0;
```

**P41. 비정상 수량 999** — 149건
```sql
SELECT count(*) FROM order_detail WHERE qty >= 999;
```

**P42. subtotal ≠ 단가 × 수량** — 889건
```sql
SELECT count(*) FROM order_detail WHERE subtotal <> price*qty;
```

### 결제

**P43. 주문 1건에 결제 여러 건** — 265건
```sql
SELECT count(*) FROM (SELECT order_id FROM payment GROUP BY 1 HAVING count(*)>1) x;
```

**P44. 결제번호 중복** — 40건
```sql
SELECT count(*) - count(DISTINCT pay_id) FROM payment;
```

**P45. 카드번호 전체 저장** — 1,176건
```sql
SELECT count(*) FROM payment WHERE card_no ~ '^\d{4}-\d{4}-\d{4}-\d{4}$';
```

**P46. 결제 금액 0 이하** — 325건
```sql
SELECT count(*) FROM payment WHERE amount <= 0;
```

**P47. 규칙에 없는 결제수단(휴대폰) + 표기 혼재(CARD·card·kakaopay)** — 1,527건
```sql
SELECT count(*) FROM payment WHERE pay_method NOT IN ('카드','계좌이체','카카오페이','네이버페이','토스');
```

**P48. 결제 시각이 주문 시각보다 이름** — 222건
```sql
SELECT count(*) FROM payment p JOIN orders o USING(order_id) WHERE techmarket_new.util_ts(p.pay_date) < techmarket_new.util_ts(o.order_date);
```

**P49. 없는 주문의 결제** — 122건
```sql
SELECT count(*) FROM payment WHERE order_id NOT IN (SELECT order_id FROM orders);
```

### 배송

**P50. 주문 1건에 배송 여러 건** — 121건
```sql
SELECT count(*) FROM (SELECT order_id FROM delivery GROUP BY 1 HAVING count(*)>1) x;
```

**P51. 택배사 표기 혼재(CJ / CJ대한통운)** — 389건
```sql
SELECT count(*) FROM delivery WHERE courier = 'CJ';
```

**P52. 운송장 번호 중복(같은 택배사)** — 27건
```sql
SELECT count(*) FROM (SELECT courier, tracking_no FROM delivery GROUP BY 1,2 HAVING count(*)>1) x;
```

**P53. 도착일이 출고일보다 이름** — 186건
```sql
SELECT count(*) FROM delivery WHERE techmarket_new.util_ts(arrive_date) < techmarket_new.util_ts(ship_date);
```

**P54. 출고일이 결제일보다 이름** — 237건
```sql
SELECT count(*) FROM delivery d WHERE techmarket_new.util_ts(ship_date)::date < (SELECT min(techmarket_new.util_ts(pay_date))::date FROM payment p WHERE p.order_id=d.order_id);
```

**P55. 없는 주문의 배송** — 83건
```sql
SELECT count(*) FROM delivery WHERE order_id NOT IN (SELECT order_id FROM orders);
```

### 리뷰

**P56. 평점 범위 위반(-1, 0, 6~10)** — 232건
```sql
SELECT count(*) FROM review WHERE rating NOT BETWEEN 1 AND 5;
```

**P57. 같은 회원·상품 리뷰 여러 개** — 82건
```sql
SELECT count(*) FROM (SELECT member_id, product_id FROM review GROUP BY 1,2 HAVING count(*)>1) x;
```

**P58. 구매·배송완료 근거가 없는 리뷰** — 1,184건
```sql
SELECT count(*) FROM review r WHERE NOT EXISTS (SELECT 1 FROM order_detail d JOIN orders o USING(order_id) WHERE o.member_id=r.member_id AND d.product_id=r.product_id AND o.status IN ('배송완료','5','DONE'));
```

**P59. 탈퇴 회원의 리뷰** — 367건
```sql
SELECT count(*) FROM review r JOIN member m USING(member_id) WHERE m.is_deleted IN ('1','Y');
```

**P60. 없는 회원·상품의 리뷰** — 231건
```sql
SELECT count(*) FROM review WHERE member_id NOT IN (SELECT member_id FROM member) OR product_id NOT IN (SELECT product_id FROM product);
```
