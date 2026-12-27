-- =============================================================
--  HerbRx · 中医门诊处方与中药代煎管理系统
--  01_schema.sql  建库 + 13 张实体表 + 1 张禁忌对照表（主键 / 外键 / CHECK / 默认值 / 索引）
--  本文件由 db/parts 下的分模块脚本合并生成，与 db\rebuild.bat 建出的库一致
--  MySQL 8.0.28 验证通过
-- =============================================================
-- =============================================================
--  HerbRx · db/parts/00_create.sql
--  建库（每个环境只跑一次；重建时它会把库清空）
--  负责人：刘宇航（合并）
-- =============================================================
DROP DATABASE IF EXISTS herb_rx;
CREATE DATABASE herb_rx DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE herb_rx;

-- =============================================================
--  HerbRx · db/parts/10_base_schema.sql
--  模块 A：基础数据与门诊（5 张表）
--      Dept 科室 / Doctor 医师 / Patient 患者
--      Registration 挂号 / Visit 接诊
--  负责人：卢义
--  依赖：只有 00_create.sql
--  被依赖：处方模块（Prescription 通过 Visit 引用本模块）
-- =============================================================
USE herb_rx;

-- A1 科室（父表：Doctor 引用）
CREATE TABLE Dept(
  dept_id   CHAR(3)     PRIMARY KEY,
  dept_name VARCHAR(20) NOT NULL,
  dept_type VARCHAR(8)  NOT NULL DEFAULT '门诊',
  CONSTRAINT ck_dept_type CHECK (dept_type IN ('门诊','医技'))
) ENGINE=InnoDB COMMENT='科室';

-- A2 医师（父表：Registration / Prescription 间接引用）
CREATE TABLE Doctor(
  doctor_id   CHAR(5)      PRIMARY KEY,
  dept_id     CHAR(3)      NOT NULL,
  doctor_name VARCHAR(20)  NOT NULL,
  title       VARCHAR(10)  NOT NULL,
  specialty   VARCHAR(50),
  reg_fee     DECIMAL(6,2) NOT NULL DEFAULT 20.00,
  is_active   TINYINT(1)   NOT NULL DEFAULT 1,
  CONSTRAINT fk_doctor_dept FOREIGN KEY (dept_id) REFERENCES Dept(dept_id),
  CONSTRAINT ck_doctor_title CHECK (title IN ('主任医师','副主任医师','主治医师','住院医师')),
  CONSTRAINT ck_doctor_fee   CHECK (reg_fee >= 0)
) ENGINE=InnoDB COMMENT='医师';

-- A3 患者（父表）
CREATE TABLE Patient(
  patient_id   CHAR(8)     PRIMARY KEY,
  patient_name VARCHAR(20) NOT NULL,
  sex          CHAR(1)     NOT NULL,
  birth        DATE,
  phone        VARCHAR(20),
  constitution VARCHAR(10),
  allergy_note VARCHAR(100),
  created_at   DATETIME    NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT ck_patient_sex CHECK (sex IN ('男','女'))
) ENGINE=InnoDB COMMENT='患者';

-- A4 挂号（交易表：一个患者一次就诊的入口）
CREATE TABLE Registration(
  reg_id     BIGINT       AUTO_INCREMENT PRIMARY KEY,
  doctor_id  CHAR(5)      NOT NULL,
  patient_id CHAR(8)      NOT NULL,
  visit_date DATE         NOT NULL,
  seq_no     INT          NOT NULL,
  fee        DECIMAL(6,2) NOT NULL,
  status     VARCHAR(6)   NOT NULL DEFAULT '已挂号',
  created_at DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_reg_doctor  FOREIGN KEY (doctor_id)  REFERENCES Doctor(doctor_id),
  CONSTRAINT fk_reg_patient FOREIGN KEY (patient_id) REFERENCES Patient(patient_id),
  CONSTRAINT ck_reg_status  CHECK (status IN ('已挂号','已就诊','已退号')),
  CONSTRAINT uk_reg_seq     UNIQUE (doctor_id, visit_date, seq_no)
) ENGINE=InnoDB COMMENT='挂号';

-- A5 接诊（与挂号 1:1）
CREATE TABLE Visit(
  visit_id   BIGINT      AUTO_INCREMENT PRIMARY KEY,
  reg_id     BIGINT      NOT NULL,
  tongue     VARCHAR(50) COMMENT '舌象',
  pulse      VARCHAR(50) COMMENT '脉象',
  syndrome   VARCHAR(50) COMMENT '中医证型',
  western_dx VARCHAR(100) COMMENT '西医诊断',
  created_at DATETIME    NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_visit_reg FOREIGN KEY (reg_id) REFERENCES Registration(reg_id),
  CONSTRAINT uk_visit_reg UNIQUE (reg_id)
) ENGINE=InnoDB COMMENT='接诊记录';

-- 按日期查当日门诊量 / 医师排班
CREATE INDEX idx_reg_date ON Registration(visit_date);

-- =============================================================
--  HerbRx · db/parts/20_pharm_schema.sql
--  模块 B：药房与库存（4 张表）
--      Herb 饮片字典 / HerbBatch 饮片批次
--      StockLog 库存流水 / Incompatible 配伍禁忌
--  负责人：罗钰翔
--  依赖：只有 00_create.sql
--  被依赖：处方模块（PrescriptionItem 引用 Herb）
-- =============================================================
USE herb_rx;

-- B1 饮片字典（父表：批次 / 明细 / 禁忌都引用它）
CREATE TABLE Herb(
  herb_id        CHAR(6)      PRIMARY KEY,
  herb_name      VARCHAR(20)  NOT NULL,
  pinyin         VARCHAR(20),
  nature         VARCHAR(20)  COMMENT '性味',
  meridian       VARCHAR(30)  COMMENT '归经',
  price_per_g    DECIMAL(8,4) NOT NULL,
  toxicity_level TINYINT      NOT NULL DEFAULT 0 COMMENT '0 无毒 / 1 小毒 / 2 有毒',
  max_dose       DECIMAL(6,1) COMMENT '单剂最大克数（毒性药必填）',
  safety_stock   DECIMAL(10,1) NOT NULL DEFAULT 0,
  CONSTRAINT ck_herb_name  CHECK (herb_name <> ''),
  CONSTRAINT ck_herb_price CHECK (price_per_g > 0),
  CONSTRAINT ck_herb_tox   CHECK (toxicity_level IN (0,1,2)),
  UNIQUE KEY uk_herb_nm (herb_name)
) ENGINE=InnoDB COMMENT='饮片字典';

-- B2 饮片批次（库存的真正载体：按批号管效期，FIFO 按 expire_date 走）
CREATE TABLE HerbBatch(
  batch_id   BIGINT       AUTO_INCREMENT PRIMARY KEY,
  herb_id    CHAR(6)      NOT NULL,
  batch_no   VARCHAR(20)  NOT NULL,
  origin     VARCHAR(30),
  in_qty     DECIMAL(10,1) NOT NULL,
  remain_qty DECIMAL(10,1) NOT NULL,
  in_date    DATE         NOT NULL,
  expire_date DATE        NOT NULL,
  CONSTRAINT fk_batch_herb FOREIGN KEY (herb_id) REFERENCES Herb(herb_id),
  CONSTRAINT uk_batch_no   UNIQUE (herb_id, batch_no),
  CONSTRAINT ck_batch_qty  CHECK (in_qty > 0 AND remain_qty >= 0 AND remain_qty <= in_qty),
  CONSTRAINT ck_batch_date CHECK (expire_date > in_date)
) ENGINE=InnoDB COMMENT='饮片批次';

-- B3 库存流水（入库 / 调剂 / 退库 / 损耗 都要留痕）
CREATE TABLE StockLog(
  log_id    BIGINT       AUTO_INCREMENT PRIMARY KEY,
  batch_id  BIGINT       NOT NULL,
  change_qty DECIMAL(10,1) NOT NULL COMMENT '付出为负，入库为正',
  log_type  VARCHAR(6)   NOT NULL,
  presc_id  BIGINT       NULL,
  oper_time DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  operator  VARCHAR(20)  NOT NULL DEFAULT 'system',
  CONSTRAINT fk_log_batch FOREIGN KEY (batch_id) REFERENCES HerbBatch(batch_id),
  CONSTRAINT ck_log_type  CHECK (log_type IN ('入库','调剂','退库','损耗')),
  CONSTRAINT ck_log_qty   CHECK (change_qty <> 0)
) ENGINE=InnoDB COMMENT='库存流水';

-- B4 配伍禁忌（十八反 / 十九畏，双向各存一条，查询不必写 OR）
CREATE TABLE Incompatible(
  id     INT         AUTO_INCREMENT PRIMARY KEY,
  herb_a CHAR(6)     NOT NULL,
  herb_b CHAR(6)     NOT NULL,
  kind   VARCHAR(6)  NOT NULL,
  note   VARCHAR(60),
  CONSTRAINT fk_inc_a FOREIGN KEY (herb_a) REFERENCES Herb(herb_id),
  CONSTRAINT fk_inc_b FOREIGN KEY (herb_b) REFERENCES Herb(herb_id),
  CONSTRAINT uk_inc   UNIQUE (herb_a, herb_b),
  CONSTRAINT ck_inc_kind CHECK (kind IN ('十八反','十九畏')),
  CONSTRAINT ck_inc_diff CHECK (herb_a <> herb_b)
) ENGINE=InnoDB COMMENT='配伍禁忌';

-- 按天 / 按类型统计流水
CREATE INDEX idx_log_time ON StockLog(oper_time);

-- =============================================================
--  HerbRx · db/parts/30_presc_schema.sql
--  模块 C：处方、调剂、配送与复诊（5 张表）
--      Prescription 处方 / PrescriptionItem 处方明细
--      DecoctionBatch 代煎批次 / Delivery 配送 / FollowUp 复诊提醒
--  负责人：刘宇航
--  依赖：模块 A（Prescription.visit_id → Visit）
--        模块 B（PrescriptionItem.herb_id → Herb）
--  所以本文件必须在 10/20 之后执行
-- =============================================================
USE herb_rx;

-- C1 处方（主表）
CREATE TABLE Prescription(
  presc_id    BIGINT       AUTO_INCREMENT PRIMARY KEY,
  visit_id    BIGINT       NOT NULL,
  doses       INT          NOT NULL DEFAULT 7 COMMENT '剂数',
  decoct_flag CHAR(1)      NOT NULL DEFAULT '1' COMMENT '1 代煎 / 0 自煎',
  decoct_fee  DECIMAL(6,2) NOT NULL DEFAULT 0,
  total_amount DECIMAL(10,2) NOT NULL DEFAULT 0,
  status      VARCHAR(6)   NOT NULL DEFAULT '待审',
  created_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_presc_visit FOREIGN KEY (visit_id) REFERENCES Visit(visit_id),
  CONSTRAINT ck_presc_doses  CHECK (doses BETWEEN 1 AND 30),
  CONSTRAINT ck_presc_flag   CHECK (decoct_flag IN ('0','1')),
  CONSTRAINT ck_presc_status CHECK (status IN ('待审','已审','已调剂','已煎','已发货','已退'))
) ENGINE=InnoDB COMMENT='处方';

-- C2 处方明细（联合主键：一张方子里一味药只能一条）
CREATE TABLE PrescriptionItem(
  presc_id      BIGINT      NOT NULL,
  herb_id       CHAR(6)     NOT NULL,
  dose_per_dose DECIMAL(6,1) NOT NULL COMMENT '每剂克数',
  decoct_type   VARCHAR(4)  NOT NULL DEFAULT '同煎',
  subtotal      DECIMAL(10,2) NOT NULL DEFAULT 0,
  PRIMARY KEY (presc_id, herb_id),
  CONSTRAINT fk_item_presc FOREIGN KEY (presc_id) REFERENCES Prescription(presc_id) ON DELETE CASCADE,
  CONSTRAINT fk_item_herb  FOREIGN KEY (herb_id)  REFERENCES Herb(herb_id),
  CONSTRAINT ck_item_dose  CHECK (dose_per_dose > 0),
  CONSTRAINT ck_item_type  CHECK (decoct_type IN ('先煎','后下','包煎','同煎','烊化'))
) ENGINE=InnoDB COMMENT='处方明细';

-- C3 代煎批次（一次煎药作业；重煎就是同一处方多条）
CREATE TABLE DecoctionBatch(
  dec_id     BIGINT      AUTO_INCREMENT PRIMARY KEY,
  presc_id   BIGINT      NOT NULL,
  machine_no VARCHAR(10),
  bags       INT         NOT NULL DEFAULT 0,
  start_time DATETIME,
  end_time   DATETIME,
  temperature DECIMAL(4,1),
  qc_result  VARCHAR(4)  NOT NULL DEFAULT '待检',
  CONSTRAINT fk_dec_presc FOREIGN KEY (presc_id) REFERENCES Prescription(presc_id),
  CONSTRAINT ck_dec_qc    CHECK (qc_result IN ('待检','合格','不合格')),
  CONSTRAINT ck_dec_bags  CHECK (bags >= 0)
) ENGINE=InnoDB COMMENT='代煎批次';

-- C4 配送（一处方一配送单）
CREATE TABLE Delivery(
  deliver_id BIGINT      AUTO_INCREMENT PRIMARY KEY,
  presc_id   BIGINT      NOT NULL,
  dec_id     BIGINT      NULL,
  receiver   VARCHAR(20) NOT NULL,
  phone      VARCHAR(20),
  address    VARCHAR(120),
  tracking_no VARCHAR(30),
  status     VARCHAR(6)  NOT NULL DEFAULT '待发货',
  CONSTRAINT fk_deliver_presc FOREIGN KEY (presc_id) REFERENCES Prescription(presc_id),
  CONSTRAINT fk_deliver_dec   FOREIGN KEY (dec_id)   REFERENCES DecoctionBatch(dec_id),
  CONSTRAINT uk_deliver_presc UNIQUE (presc_id),
  CONSTRAINT ck_deliver_status CHECK (status IN ('待发货','已发货','已签收'))
) ENGINE=InnoDB COMMENT='配送';

-- 这味药都开给谁（药材追溯）
CREATE INDEX idx_item_herb ON PrescriptionItem(herb_id);

-- C5 复诊提醒（一次接诊只约定一次复诊，所以 visit_id 加唯一约束）
--    到期判定不在这里做，交给视图 v_followup_due：7 天内到期且仍「待提醒」的才要回访
CREATE TABLE FollowUp(
  follow_id     BIGINT       AUTO_INCREMENT PRIMARY KEY,
  visit_id      BIGINT       NOT NULL,
  next_date     DATE         NOT NULL COMMENT '约定复诊日期',
  remind_status VARCHAR(4)   NOT NULL DEFAULT '待提醒',
  note          VARCHAR(100) COMMENT '医嘱摘要，回访时提醒患者',
  created_at    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_follow_visit FOREIGN KEY (visit_id) REFERENCES Visit(visit_id) ON DELETE CASCADE,
  CONSTRAINT uk_follow_visit UNIQUE (visit_id),
  CONSTRAINT ck_follow_status CHECK (remind_status IN ('待提醒','已提醒','已复诊','已取消'))
) ENGINE=InnoDB COMMENT='复诊提醒';

-- 到期回访按日期排，单独给一个索引
CREATE INDEX idx_follow_date ON FollowUp(next_date, remind_status);
