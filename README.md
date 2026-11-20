# HerbRx · 中医门诊处方与中药代煎管理系统

数据库课程设计（3 人小组）。选题范围：中医门诊**一张处方从开到取**的闭环——
挂号 → 辨证接诊 → 开方 → 审方（配伍禁忌 / 毒性限量）→ 按克调剂扣批次库存 → 代煎 → 配送。

- 数据库：MySQL 8.0（触发器 + 存储过程 + 视图 + 约束）
- 后端：Flask + PyMySQL（只做编排，业务规则在数据库里）
- 前端：Jinja2 模板 + 原生 JS（无框架，够用）

## 快速跑起来

```bash
# 1 建库（按顺序执行，三条都要）
mysql -u root -p < db/01_schema.sql
mysql -u root -p < db/02_seed.sql
mysql -u root -p < db/03_rules.sql

# 2 起后端（需要 flask / pymysql）
pip install -r backend/requirements.txt
python backend/app.py     # 打开 http://127.0.0.1:5000

# 3 想按演示剧本走一遍（七幕）
mysql -u root -p < db/04_demo.sql
```

数据库连接默认 `127.0.0.1:3306 / root / 123456 / herb_rx`，可用环境变量
`HERBRX_HOST`、`HERBRX_PORT`、`HERBRX_USER`、`HERBRX_PASSWORD`、`HERBRX_DB` 覆盖。

## 五条硬规则写在哪

| 规则 | 内容 | 落点 |
|---|---|---|
| R1 | 十八反、十九畏同方即拒 | `trg_item_bi` + `Incompatible` 对照表 |
| R2 | 毒性药单剂限量 | `Herb.max_dose` + `trg_item_bi` |
| R3 | 按克 FIFO 扣批次，不足整单回滚 | `sp_dispense` + 事务 |
| R4 | 处方状态不可跳级 | `trg_presc_bu` |
| R5 | 金额 = 明细小计 + 代煎费 | `trg_item_bi` + `sp_recalc_amount` + `v_presc_amount` 对账 |

## 目录

```
db/        建库、数据、规则、演示、测试脚本
backend/   Flask 应用（app.py / db.py）
web/       Jinja2 模板与静态资源
docs/      分工、运行手册、AI 协作记录
```
