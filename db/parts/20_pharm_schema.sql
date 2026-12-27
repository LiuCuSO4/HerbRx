-- =============================================================
--  HerbRx · db/parts/20_pharm_schema.sql
--  模块 B：药房与库存（4 张表）
--      Herb 饮片字典 / HerbBatch 饮片批次
--      StockLog 库存流水 / Incompatible 配伍禁忌
--  负责人：卢义（Herb / HerbBatch / StockLog；Incompatible 由组长刘宇航负责约束与触发器）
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
