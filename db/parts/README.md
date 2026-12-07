# db/parts —— 三人分工的建库脚本

一个文件 = 一个人的活。三个人各自只改自己那两个文件，合并时不会打架。

| 文件 | 内容 | 负责人 |
| --- | --- | --- |
| `00_create.sql` | 建库（会 DROP 整个库，慎用） | 刘宇航 |
| `10_base_schema.sql` | Dept / Doctor / Patient / Registration / Visit | 卢义 |
| `11_base_seed.sql` | 3 科室、4 医师、5 患者 | 卢义 |
| `20_pharm_schema.sql` | Herb / HerbBatch / StockLog / Incompatible | 罗钰翔 |
| `21_pharm_seed.sql` | 22 味饮片、23 个批次、入库流水、4 条禁忌 | 罗钰翔 |
| `30_presc_schema.sql` | Prescription / PrescriptionItem / DecoctionBatch / Delivery | 刘宇航 |
| `31_presc_seed.sql` | 占位（处方由 04_demo.sql 产生） | 刘宇航 |

## 执行顺序（不能换）

```
00_create.sql     建库
10_base_schema.sql   ┐
11_base_seed.sql     │ 模块 A
20_pharm_schema.sql  ┐
21_pharm_seed.sql    │ 模块 B
30_presc_schema.sql  ┐
31_presc_seed.sql    │ 模块 C（引用 A 的 Visit、B 的 Herb）
db/03_rules.sql     触发器 / 存储过程 / 视图（依赖全部三张表）
db/04_demo.sql      七幕剧本，生成处方数据
```

依赖方向：**A、B 互相独立 → C 同时依赖 A 和 B**。所以 `20_pharm_schema.sql`
必须在 `30_presc_schema.sql` 之前跑，否则 `fk_item_herb` 会报 1824。

## 重建整个库

```bat
db\rebuild.bat
```

或手动：

```bash
mysql -u root -p < db/parts/00_create.sql
mysql -u root -p herb_rx < db/parts/10_base_schema.sql
mysql -u root -p herb_rx < db/parts/11_base_seed.sql
mysql -u root -p herb_rx < db/parts/20_pharm_schema.sql
mysql -u root -p herb_rx < db/parts/21_pharm_seed.sql
mysql -u root -p herb_rx < db/parts/30_presc_schema.sql
mysql -u root -p herb_rx < db/parts/31_presc_seed.sql
mysql -u root -p herb_rx < db/03_rules.sql
mysql -u root -p herb_rx < db/04_demo.sql
```

## 每人要交的东西

- 卢义：`10_base_schema.sql` + `11_base_seed.sql`，改完自己跑一遍
  `mysql -u root -p herb_rx < db/parts/10_base_schema.sql` 不报错。
- 罗钰翔：`20_pharm_schema.sql` + `21_pharm_seed.sql`，同上。
- 刘宇航：`30/31`、`03_rules.sql`、`04_demo.sql`，以及把三条分支合到 main 并跑通 `rebuild.bat`。
