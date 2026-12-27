-- =============================================================
--  HerbRx · db/parts/30_presc_schema.sql
--  模块 C：处方、调剂、配送与复诊（5 张表）
--      Prescription 处方 / PrescriptionItem 处方明细
--      DecoctionBatch 代煎批次 / Delivery 配送 / FollowUp 复诊提醒
--  负责人：刘宇航（处方 / 调剂 / 复诊）、罗钰翔（DecoctionBatch / Delivery）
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
