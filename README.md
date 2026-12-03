# 테크마켓 DB 진단·재설계·이관 (4번 담당)

기존 `techmarket` 스키마(읽기 전용)를 진단하고, 규칙을 DB가 지키는 `techmarket_new` 스키마로 정제·이관한 뒤 R1~R7 리포트를 뽑았다.

## 파일
| 파일 | 내용 |
|---|---|
| 1_problems.sql / report_1_problems.md | 기존 DB 문제점 60개: 근거 쿼리 · 건수 · 해결 방안 |
| 2_schema_new.sql / erd/erd_new.png | 새 스키마 DDL (17개 테이블, PK·FK·UNIQUE·CHECK·트리거) 와 ERD |
| 3_migrate.sql / report_3_migration.md | 정제·이관 SQL (한 트랜잭션), 고칠 것·지울 것·보류할 것과 이유 |
| 4_reports.sql / report_4_R1-R7.md | R1~R7 리포트 SQL과 결과 |
| 5_verify.sql | 무결성 검증: A01~A27 위반 0건, B01~B24 위반 시도 차단 |

## 실행 순서 (pgAdmin Query Tool)
1. techmarket.sql (원본 적재, 이미 있으면 생략)
2. 2_schema_new.sql → 3_migrate.sql → 5_verify.sql → 4_reports.sql

## 기준 (팀 확인 필요)
- 기준일 2026-12-03 고정
- 매출 = 결제완료 금액, 취소·환불은 환불한 달에서 차감
- 상태값 매핑: 주문완료→주문접수, PAID→결제완료, 3→배송준비, SHIPPING→배송중, 5→배송완료, DONE→구매확정
- R3 등급: 최근 1년 구매확정 금액 BRONZE < 30만 ≤ SILVER < 100만 ≤ GOLD < 300만 ≤ VIP
- 쿠폰은 존재 · 기간 내 · 최소주문금액 충족일 때만 할인 인정
