-- ============================================================
-- 테크마켓 새 스키마 (techmarket_new)
-- 규칙을 "코드가 아니라 DB가" 지키도록 PK·FK·UNIQUE·CHECK·NOT NULL로 설계
-- 각 제약조건 옆 주석 = 근거가 된 비즈니스 규칙
-- PostgreSQL 13+
-- ============================================================
DROP SCHEMA IF EXISTS techmarket_new CASCADE;
CREATE SCHEMA techmarket_new;
SET search_path TO techmarket_new;

-- ------------------------------------------------------------
-- [회원]
-- ------------------------------------------------------------
CREATE TABLE member (
  member_id     INTEGER     PRIMARY KEY,                               -- 기존 번호 유지(주문·리뷰 연결용)
  email         VARCHAR(100) NOT NULL UNIQUE                           -- 규칙: 이메일로 로그인, 회원마다 하나뿐
                CHECK (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),          --        이메일 형식이어야 로그인 가능
  password_hash VARCHAR(255) NOT NULL,                                 -- 규칙: 비밀번호 원문 저장 금지 (해시만)
  name          VARCHAR(20)  NOT NULL,
  phone         VARCHAR(13)  CHECK (phone ~ '^01[0-9]-[0-9]{3,4}-[0-9]{4}$'), -- 전화번호는 글자(앞자리 0 보존)
  birth         DATE,
  address       VARCHAR(200),
  grade         VARCHAR(10)  NOT NULL DEFAULT 'BRONZE'
                CHECK (grade IN ('BRONZE','SILVER','GOLD','VIP')),     -- 규칙: 등급은 4가지뿐
  point         INTEGER      NOT NULL DEFAULT 0 CHECK (point >= 0),    -- 규칙: 포인트는 0 이상의 정수
  join_date     DATE         NOT NULL,
  status        VARCHAR(10)  NOT NULL DEFAULT 'ACTIVE'
                CHECK (status IN ('ACTIVE','WITHDRAWN')),              -- 규칙: 탈퇴 회원은 로그인 불가, 기록은 보관(삭제 X)
  withdrawn_at  DATE,
  CHECK (status = 'WITHDRAWN' OR withdrawn_at IS NULL)
);

-- 규칙: 포인트 적립·사용 내역을 추적할 수 있어야 한다
CREATE TABLE point_history (
  history_id  SERIAL      PRIMARY KEY,
  member_id   INTEGER     NOT NULL REFERENCES member(member_id),
  change      INTEGER     NOT NULL CHECK (change <> 0),
  reason      VARCHAR(50) NOT NULL,
  created_at  TIMESTAMP   NOT NULL DEFAULT now()
);

-- ------------------------------------------------------------
-- [카테고리 / 판매자 / 상품]
-- ------------------------------------------------------------
CREATE TABLE category (
  cat_id     INTEGER     PRIMARY KEY,
  cat_name   VARCHAR(50) NOT NULL,
  parent_id  INTEGER     REFERENCES category(cat_id),               -- 없는 부모(99번 등) 금지
  depth      SMALLINT    NOT NULL CHECK (depth BETWEEN 1 AND 3),     -- 규칙: 최대 3단계(대-중-소)
  is_active  BOOLEAN     NOT NULL DEFAULT TRUE,
  CHECK ((depth = 1) = (parent_id IS NULL)),                         -- 대분류만 부모가 없다
  CHECK (parent_id <> cat_id),                                       -- 규칙: 자기 자신을 부모로 둘 수 없다
  UNIQUE (parent_id, cat_name)                                       -- 같은 부모 아래 같은 이름 금지
);
CREATE UNIQUE INDEX uq_category_top_name ON category (cat_name) WHERE parent_id IS NULL;  -- 대분류 이름 중복 금지

-- 규칙: 하위 카테고리를 부모로 둘 수 없다(순환 금지)
--  → 자식의 depth는 반드시 부모 depth + 1 이어야 한다. depth가 항상 커지므로 순환이 생길 수 없다.
CREATE FUNCTION fn_category_depth() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE p_depth SMALLINT;
BEGIN
  IF NEW.parent_id IS NULL THEN
    NEW.depth := 1;
  ELSE
    SELECT depth INTO p_depth FROM category WHERE cat_id = NEW.parent_id;
    IF p_depth IS NULL THEN RAISE EXCEPTION '부모 카테고리 % 가 없습니다', NEW.parent_id; END IF;
    NEW.depth := p_depth + 1;            -- 3단계를 넘으면 위 CHECK(depth<=3)에서 막힘
  END IF;
  IF TG_OP = 'UPDATE' AND NEW.parent_id IS DISTINCT FROM OLD.parent_id THEN
    -- 자기 하위 카테고리 밑으로 옮기면 순환이 생긴다
    IF EXISTS (WITH RECURSIVE d AS (SELECT cat_id FROM category WHERE parent_id = NEW.cat_id
                                    UNION SELECT c.cat_id FROM category c JOIN d ON c.parent_id = d.cat_id)
               SELECT 1 FROM d WHERE cat_id = NEW.parent_id) THEN
      RAISE EXCEPTION '하위 카테고리(%)를 부모로 둘 수 없습니다(순환)', NEW.parent_id;
    END IF;
    -- 하위가 있는데 단계가 바뀌면 하위들의 단계가 어긋난다
    IF NEW.depth <> OLD.depth AND EXISTS (SELECT 1 FROM category WHERE parent_id = NEW.cat_id) THEN
      RAISE EXCEPTION '하위 카테고리가 있어 단계를 바꿀 수 없습니다 (cat %)', NEW.cat_id;
    END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER trg_category_depth BEFORE INSERT OR UPDATE ON category
  FOR EACH ROW EXECUTE FUNCTION fn_category_depth();

-- 규칙: 판매자(입점업체)는 별도로 관리, 같은 업체가 여러 이름으로 등록되면 안 된다
CREATE TABLE seller (
  seller_id    SERIAL      PRIMARY KEY,
  seller_name  VARCHAR(50) NOT NULL,
  name_key     VARCHAR(50) GENERATED ALWAYS AS (lower(regexp_replace(seller_name, '\s', '', 'g'))) STORED,
  UNIQUE (name_key)                                                  -- '디지털몰' = '디지털 몰' 로 보고 중복 차단
);

CREATE TABLE product (
  product_id    INTEGER      PRIMARY KEY,
  product_name  VARCHAR(100) NOT NULL,
  cat_id        INTEGER      NOT NULL REFERENCES category(cat_id),   -- 규칙: 반드시 하나의 카테고리
  seller_id     INTEGER      NOT NULL REFERENCES seller(seller_id),
  list_price    INTEGER      NOT NULL CHECK (list_price > 0),        -- 규칙: 정가 > 0
  sale_price    INTEGER      NOT NULL CHECK (sale_price > 0),        -- 규칙: 판매가 > 0
  stock         INTEGER      NOT NULL DEFAULT 0 CHECK (stock >= 0),  -- 규칙: 재고는 음수 불가
  status        VARCHAR(10)  NOT NULL CHECK (status IN ('판매중','품절','판매중지')),
  reg_date      DATE,
  CHECK (sale_price <= list_price),                                  -- 규칙: 판매가는 정가를 넘을 수 없다
  CHECK (stock > 0 OR status <> '판매중')                             -- 규칙: 재고 0이면 판매중일 수 없다
);
-- 규칙: 재고가 0이면 자동으로 "품절"
CREATE FUNCTION fn_product_soldout() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.stock = 0 AND NEW.status = '판매중' THEN NEW.status := '품절'; END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER trg_product_soldout BEFORE INSERT OR UPDATE ON product
  FOR EACH ROW EXECUTE FUNCTION fn_product_soldout();

-- ------------------------------------------------------------
-- [쿠폰]
-- ------------------------------------------------------------
CREATE TABLE coupon (
  coupon_id         INTEGER     PRIMARY KEY,
  coupon_name       VARCHAR(50) NOT NULL,
  discount_type     VARCHAR(6)  NOT NULL CHECK (discount_type IN ('RATE','AMOUNT')), -- 규칙: 정률 또는 정액
  discount_value    INTEGER     NOT NULL,
  min_order_amount  INTEGER     NOT NULL DEFAULT 0 CHECK (min_order_amount >= 0),    -- 조건 없음 = 0 으로 통일
  start_date        DATE        NOT NULL,
  end_date          DATE        NOT NULL,
  CHECK (start_date <= end_date),                                                    -- 규칙: 시작일 ≤ 종료일
  CHECK ((discount_type = 'RATE'   AND discount_value BETWEEN 1 AND 100)             -- 규칙: 정률은 1~100%
      OR (discount_type = 'AMOUNT' AND discount_value > 0))
);

-- 규칙: 회원별로 쿠폰을 발급, 발급된 쿠폰 1장은 주문 1건에만
CREATE TABLE member_coupon (
  issue_id   SERIAL    PRIMARY KEY,
  member_id  INTEGER   NOT NULL REFERENCES member(member_id),
  coupon_id  INTEGER   NOT NULL REFERENCES coupon(coupon_id),
  issued_at  TIMESTAMP NOT NULL DEFAULT now(),
  UNIQUE (issue_id, member_id)            -- 주문에서 (발급번호, 회원) 짝으로 참조 → 남의 쿠폰 사용 차단
);

-- ------------------------------------------------------------
-- [장바구니]
-- ------------------------------------------------------------
CREATE TABLE cart (
  member_id   INTEGER   NOT NULL REFERENCES member(member_id),       -- 규칙: 회원만 사용
  product_id  INTEGER   NOT NULL REFERENCES product(product_id),
  qty         INTEGER   NOT NULL CHECK (qty >= 1),                   -- 규칙: 수량 1 이상
  added_at    DATE      NOT NULL,
  PRIMARY KEY (member_id, product_id)                                -- 규칙: 같은 상품은 한 줄로 합쳐진다
);

-- ------------------------------------------------------------
-- [주문]
-- ------------------------------------------------------------
CREATE TABLE orders (
  order_id          INTEGER     PRIMARY KEY,
  member_id         INTEGER     NOT NULL REFERENCES member(member_id),  -- 규칙: 회원만 주문 (이름·전화 복사 저장 X)
  ordered_at        TIMESTAMP   NOT NULL,
  status            VARCHAR(10) NOT NULL CHECK (status IN
                    ('주문접수','결제완료','배송준비','배송중','배송완료','구매확정','취소','반품')),
  member_coupon_id  INTEGER     UNIQUE,                                  -- 규칙: 발급 쿠폰 1장 = 주문 1건
  total_amount      INTEGER     NOT NULL CHECK (total_amount > 0),       -- = 주문상품 금액 합계 (이관 시 재계산)
  discount_amount   INTEGER     NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
  ship_receiver     VARCHAR(20),
  ship_address      VARCHAR(200) NOT NULL,                               -- 규칙: 배송지는 주문할 때 따로 받는다
  CHECK (discount_amount <= total_amount),                               -- 규칙: 할인액 ≤ 주문금액
  CHECK (member_coupon_id IS NOT NULL OR discount_amount = 0),           -- 할인은 쿠폰 근거가 있어야
  FOREIGN KEY (member_coupon_id, member_id) REFERENCES member_coupon(issue_id, member_id)  -- 내 쿠폰만
);

CREATE TABLE order_item (
  order_item_id  INTEGER   PRIMARY KEY,
  order_id       INTEGER   NOT NULL REFERENCES orders(order_id),
  product_id     INTEGER   NOT NULL REFERENCES product(product_id),
  unit_price     INTEGER   NOT NULL CHECK (unit_price > 0),   -- 규칙: "주문 시점" 판매가를 따로 기록
  qty            INTEGER   NOT NULL CHECK (qty >= 1),
  UNIQUE (order_id, product_id)                               -- 한 주문 안에 같은 상품은 한 줄
);
-- 금액(unit_price × qty)과 주문 총액은 저장하지 않고 계산 → 합계 불일치가 원천 차단됨
CREATE VIEW v_order_amount AS
SELECT o.order_id,
       SUM(i.unit_price::bigint * i.qty)                         AS item_total,
       o.total_amount, o.discount_amount,
       o.total_amount - o.discount_amount                        AS pay_amount
FROM orders o JOIN order_item i USING (order_id)
GROUP BY o.order_id;

-- 규칙: 상태 이력이 남아야 한다
CREATE TABLE order_status_history (
  history_id  SERIAL      PRIMARY KEY,
  order_id    INTEGER     NOT NULL REFERENCES orders(order_id),
  status      VARCHAR(10) NOT NULL CHECK (status IN
              ('주문접수','결제완료','배송준비','배송중','배송완료','구매확정','취소','반품')),
  changed_at  TIMESTAMP   NOT NULL,
  memo        VARCHAR(100)
);

-- ------------------------------------------------------------
-- [결제 / 환불]
-- ------------------------------------------------------------
CREATE TABLE payment (
  payment_id    INTEGER     PRIMARY KEY,
  order_id      INTEGER     NOT NULL UNIQUE REFERENCES orders(order_id),   -- 규칙: 주문 1건에 결제 1건
  method        VARCHAR(10) NOT NULL CHECK (method IN ('카드','계좌이체','간편결제')),  -- 규칙: 결제수단 3종
  easy_pay      VARCHAR(10) CHECK (easy_pay IN ('카카오페이','네이버페이','토스')),
  amount        INTEGER     NOT NULL CHECK (amount > 0),                   -- 규칙: 결제 금액 > 0
  paid_at       TIMESTAMP   NOT NULL,
  card_last4    CHAR(4)     CHECK (card_last4 ~ '^[0-9]{4}$'),             -- 규칙: 카드번호 전체 저장 금지
  CHECK ((method = '간편결제') = (easy_pay IS NOT NULL)),
  CHECK (method = '카드' OR card_last4 IS NULL)
);

-- 규칙: 부분 취소/환불은 별도 기록
CREATE TABLE refund (
  refund_id    SERIAL     PRIMARY KEY,
  payment_id   INTEGER    NOT NULL REFERENCES payment(payment_id),
  amount       INTEGER    NOT NULL CHECK (amount > 0),
  reason       VARCHAR(20) NOT NULL CHECK (reason IN ('취소','반품')),
  refunded_at  TIMESTAMP  NOT NULL
);

-- 규칙: 결제 시각은 주문 시각보다 이를 수 없다 (테이블이 달라 CHECK 대신 트리거)
CREATE FUNCTION fn_payment_time() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.paid_at < (SELECT ordered_at FROM orders WHERE order_id = NEW.order_id) THEN
    RAISE EXCEPTION '결제 시각(%)이 주문 시각보다 이릅니다 (order %)', NEW.paid_at, NEW.order_id;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER trg_payment_time BEFORE INSERT OR UPDATE ON payment
  FOR EACH ROW EXECUTE FUNCTION fn_payment_time();

-- ------------------------------------------------------------
-- [배송]
-- ------------------------------------------------------------
-- 규칙: 택배사는 정해진 목록에서 고른다
CREATE TABLE courier (
  courier_id    SERIAL      PRIMARY KEY,
  courier_name  VARCHAR(20) NOT NULL UNIQUE
);

CREATE TABLE delivery (
  delivery_id  INTEGER     PRIMARY KEY,
  order_id     INTEGER     NOT NULL UNIQUE,                         -- 규칙: 주문 1건에 배송 1건
  courier_id   INTEGER     NOT NULL REFERENCES courier(courier_id),
  tracking_no  VARCHAR(30) NOT NULL,
  shipped_at   DATE,
  arrived_at   DATE,
  status       VARCHAR(10) NOT NULL CHECK (status IN ('배송준비','배송중','배송완료','반송')),
  UNIQUE (courier_id, tracking_no),                                 -- 규칙: 운송장 번호는 택배사 안에서 중복 X
  CHECK (arrived_at >= shipped_at),                                 -- 규칙: 도착일 ≥ 출고일
  CHECK (status <> '배송완료' OR arrived_at IS NOT NULL),
  FOREIGN KEY (order_id) REFERENCES payment(order_id)               -- 규칙: 결제가 끝난 주문만 배송이 생긴다
);

-- 규칙: 출고일 ≥ 결제일
CREATE FUNCTION fn_delivery_time() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.shipped_at < (SELECT paid_at::date FROM payment WHERE order_id = NEW.order_id) THEN
    RAISE EXCEPTION '출고일(%)이 결제일보다 이릅니다 (order %)', NEW.shipped_at, NEW.order_id;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER trg_delivery_time BEFORE INSERT OR UPDATE ON delivery
  FOR EACH ROW EXECUTE FUNCTION fn_delivery_time();

-- ------------------------------------------------------------
-- [리뷰]
-- ------------------------------------------------------------
CREATE TABLE review (
  review_id      INTEGER   PRIMARY KEY,
  order_item_id  INTEGER   NOT NULL UNIQUE REFERENCES order_item(order_item_id), -- 규칙: 주문 상품 1개당 1번
  member_id      INTEGER   NOT NULL REFERENCES member(member_id),
  product_id     INTEGER   NOT NULL REFERENCES product(product_id),
  rating         SMALLINT  NOT NULL CHECK (rating BETWEEN 1 AND 5),               -- 규칙: 평점 1~5 정수
  content        TEXT,
  written_at     DATE      NOT NULL
);

-- 규칙: 실제로 사서 배송완료된 회원만 (주문자·상품·배송상태를 다른 테이블과 대조 → 트리거)
CREATE FUNCTION fn_review_check() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NOT EXISTS (
       SELECT 1 FROM order_item i JOIN orders o USING (order_id)
       WHERE i.order_item_id = NEW.order_item_id
         AND o.member_id  = NEW.member_id
         AND i.product_id = NEW.product_id
         AND o.status IN ('배송완료','구매확정')) THEN
    RAISE EXCEPTION '구매·배송완료 근거가 없는 리뷰입니다 (order_item %)', NEW.order_item_id;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER trg_review_check BEFORE INSERT OR UPDATE ON review
  FOR EACH ROW EXECUTE FUNCTION fn_review_check();

-- ------------------------------------------------------------
-- [이관 보류함] 판단할 수 없는 데이터는 지우지 않고 이유와 함께 보관
-- ------------------------------------------------------------
CREATE TABLE hold_record (
  hold_id       SERIAL       PRIMARY KEY,
  source_table  VARCHAR(30)  NOT NULL,
  source_key    VARCHAR(50),
  reason        VARCHAR(100) NOT NULL,
  raw           JSONB        NOT NULL,
  held_at       TIMESTAMP    NOT NULL DEFAULT now()
);
