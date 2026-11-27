-- =============================================================
--  HerbRx · 中医门诊处方与中药代煎管理系统
--  01_schema.sql  建库 + 12 张表（主键 / 外键 / CHECK / 默认值）
--  MySQL 8.0.28 验证通过
-- =============================================================
DROP DATABASE IF EXISTS herb_rx;
CREATE DATABASE herb_rx DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE herb_rx;

-- 1 科室（父表：Doctor 引用）
CREATE TABLE Dept(
  dept_id   CHAR(3)     PRIMARY KEY,
  dept_name VARCHAR(20) NOT NULL,
  dept_type VARCHAR(8)  NOT NULL DEFAULT '门诊',
  CONSTRAINT ck_dept_type CHECK (dept_type IN ('门诊','医技'))
) ENGINE=InnoDB COMMENT='科室';

-- 2 医师（父表：Registration / Prescription 间接引用）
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

-- 3 患者（父表）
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

-- 4 挂号（交易表：一个患者一次就诊的入口）
CREATE TABLE Registration(
  reg_id     BIGINT       AUTO_INCREMENT PRIMARY KEY,
  patient_id CHAR(8)      NOT NULL,
  doctor_id  CHAR(5)      NOT NULL,
  visit_date DATE         NOT NULL,
  seq_no     INT          NOT NULL,
  fee        DECIMAL(6,2) NOT NULL,
  status     VARCHAR(6)   NOT NULL DEFAULT '已挂号',
  created_at DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_reg_patient FOREIGN KEY (patient_id) REFERENCES Patient(patient_id),
  CONSTRAINT fk_reg_doctor  FOREIGN KEY (doctor_id)  REFERENCES Doctor(doctor_id),
  CONSTRAINT ck_reg_status  CHECK (status IN ('已挂号','已就诊','已退号')),
  CONSTRAINT uk_reg_seq     UNIQUE (doctor_id, visit_date, seq_no)
) ENGINE=InnoDB COMMENT='挂号';

-- 5 接诊（与挂号 1:1）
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

-- 6 饮片字典（父表：批次 / 明细 / 禁忌）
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
  CONSTRAINT uk_herb_name CHECK (herb_name <> ''),
  CONSTRAINT ck_herb_price CHECK (price_per_g > 0),
  CONSTRAINT ck_herb_tox   CHECK (toxicity_level IN (0,1,2)),
  UNIQUE KEY uk_herb_nm (herb_name)
) ENGINE=InnoDB COMMENT='饮片字典';

-- 7 饮片批次（库存的真正载体：按批号管效期）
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

-- 8 处方（主表）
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
  CONSTRAINT ck_presc_doses CHECK (doses BETWEEN 1 AND 30),
  CONSTRAINT ck_presc_flag  CHECK (decoct_flag IN ('0','1')),
  CONSTRAINT ck_presc_status CHECK (status IN ('待审','已审','已调剂','已煎','已发货','已退'))
) ENGINE=InnoDB COMMENT='处方';

-- 9 处方明细（联合主键：一张方子里一味药只能一条）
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

-- 10 库存流水（每一次入库/调剂/退库/损耗都留痕）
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

-- 11 代煎批次（一次煎药作业，可能一单多条）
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

-- 12 配送（一处方一配送单）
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

-- 13 配伍禁忌对照（十八反 / 十九畏）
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

-- 14 查询索引：明细与流水按「追溯」「统计」两类查询各补一个
CREATE INDEX idx_item_herb ON PrescriptionItem(herb_id);   -- 这味药都开给谁（药材追溯）
CREATE INDEX idx_log_time  ON StockLog(oper_time);         -- 按天/按类型统计流水
CREATE INDEX idx_reg_date  ON Registration(visit_date);    -- 当日门诊量、医师排班
