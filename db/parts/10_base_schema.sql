-- =============================================================
--  HerbRx · db/parts/10_base_schema.sql
--  模块 A：基础数据与门诊（5 张表）
--      Dept 科室 / Doctor 医师 / Patient 患者
--      Registration 挂号 / Visit 接诊
--  负责人：刘宇航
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
