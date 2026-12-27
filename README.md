# HerbRX
中医门诊处方与中药代煎管理系统 HerbRX------奶蛙小组的数据库程序设计

患者到中医院看门诊，先挂号选科室和医师；医师问诊后记录主诉、舌象、脉象，给出中医证型（例如「肝阳上亢」）；然后开方——不是开成药，而是开一张由十几味饮片组成的处方，每味药写明每剂用多少克，共开几剂，并标注某几味要先煎、后下、包煎或烊化。
处方要先审方：一是查配伍禁忌（十八反、十九畏），二是查毒性饮片的单剂用量是否超限。审方通过后，中药师按「每剂克数 × 剂数」从药柜抓药，这一步会真正消耗库存；如果患者选择代煎，药房把药送到煎药室，按批次煎煮、装袋、质检，再配送给患者，并约定复诊时间。
这套流程里最值得写成数据库规则的，恰恰是那些「错了会出人命」的地方：禁忌药对不能同时出现在一张处方里；毒性药不能超量；库存不足不能抓药；没质检合格的代煎药不能发出去。本项目就把这四件事做成约束。



## 技术栈

- 数据库：MySQL 8.0（触发器 + 存储过程 + 视图 + 约束）
- 后端：Flask + PyMySQL
- 前端：Jinja2 模板 + 原生 JS

## 快速运行

```bash
# Windows 一键重建（按顺序建库 → 基础数据 → 触发器/存储过程/视图 → 演示剧本）
db\rebuild.bat
# 或手动按顺序执行（等价的三个脚本）
mysql -u root -p < db/01_schema.sql
mysql -u root -p < db/02_seed.sql
mysql -u root -p < db/03_rules.sql

pip install -r backend/requirements.txt
python backend/app.py          # http://127.0.0.1:5000

mysql -u root -p --force  < db/04_demo.sql     # 八幕演示（第 8 幕为复诊提醒）
mysql -u root -p --table --force < db/05_tests.sql   # 十三条规则自测（T11~T13 为复诊提醒）
```

连接默认 `127.0.0.1:3306 / root / 123456 / herb_rx`，可用 `HERBRX_HOST`、`HERBRX_PORT`、
`HERBRX_USER`、`HERBRX_PASSWORD`、`HERBRX_DB` 覆盖。

## 明确的五个要点

| 规则 | 内容 | 落点 |
|---|---|---|
| R1 | 十八反、十九畏同方即拒 | `trg_item_bi` + `Incompatible` 对照表 |
| R2 | 毒性药单剂限量 | `Herb.max_dose` + `trg_item_bi` |
| R3 | 按克 FIFO 扣批次，不足整单回滚 | `sp_dispense` + 事务 |
| R4 | 处方状态不可跳级 | `trg_presc_bu` |
| R5 | 金额 = 明细小计 + 代煎费 | `trg_item_bi` + `sp_recalc_amount` + `v_presc_amount` 对账 |

复诊提醒（模块 C）：`FollowUp` 挂在接诊上（`UNIQUE(visit_id)`，一次接诊只约定一次）；
视图 `v_followup_due` 列出 7 天内待回访的约定，`/followups` 页面可新增约定、标记已提醒/已复诊/已取消。

## 数据模型

![E-R 图](docs/img/er.png)

13 张实体表 + 1 张配伍禁忌对照表；横向读即主链「科室 → 医师 → 挂号 → 接诊 → 处方 → 明细」，
右侧是复诊与库存两条侧链。逐表字段、约束与索引见 [`docs/数据库设计说明.md`](docs/数据库设计说明.md)。

## 目录

```
db/        建库、数据、规则、演示、测试脚本
backend/   Flask 应用（app.py / db.py）
web/       Jinja2 模板与静态资源
docs/      分工与进度、运行手册、数据库设计说明、AI 协作记录
```

## 文档

- `docs/数据库设计说明.md`：E-R、关系模式、约束与索引
- `docs/运行手册.md`：建库、启动、演示、常见报错
- `docs/分工与进度.md`：三人分工
- `docs/AI协作记录.md`：数据库部分与 AI 的完整协作过程
