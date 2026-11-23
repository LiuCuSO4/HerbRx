-- =============================================================
--  HerbRx · 03_rules.sql
--  把五条业务规则写进数据库：R1 配伍禁忌 / R2 毒性限量 /
--  R3 按克 FIFO 扣批次 / R4 状态机 / R5 金额一致
-- =============================================================
USE herb_rx;

-- ---------------------------------------------------------------
-- R1 + R2 + R5：明细插入前的检查与小计计算
-- ---------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_item_bi;
DELIMITER $$
CREATE TRIGGER trg_item_bi BEFORE INSERT ON PrescriptionItem
FOR EACH ROW
BEGIN
  DECLARE v_doses  INT;
  DECLARE v_price  DECIMAL(8,4);
  DECLARE v_tox    TINYINT;
  DECLARE v_max    DECIMAL(6,1);
  DECLARE v_name   VARCHAR(20);
  DECLARE v_bad    VARCHAR(20);
  DECLARE v_kind   VARCHAR(6);
  DECLARE v_msg    VARCHAR(120);

  SELECT doses INTO v_doses FROM Prescription WHERE presc_id = NEW.presc_id;
  IF v_doses IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'R0 处方不存在，不能加明细';
  END IF;

  SELECT herb_name, price_per_g, toxicity_level, max_dose
    INTO v_name, v_price, v_tox, v_max
    FROM Herb WHERE herb_id = NEW.herb_id;

  -- R1 配伍禁忌：新药与本方已有药是否命中禁忌表
  SELECT i.kind, IF(i.herb_a = NEW.herb_id, h2.herb_name, h1.herb_name)
    INTO v_kind, v_bad
    FROM Incompatible i
    JOIN Herb h1 ON h1.herb_id = i.herb_a
    JOIN Herb h2 ON h2.herb_id = i.herb_b
   WHERE (i.herb_a = NEW.herb_id
          AND i.herb_b IN (SELECT herb_id FROM PrescriptionItem WHERE presc_id = NEW.presc_id))
      OR (i.herb_b = NEW.herb_id
          AND i.herb_a IN (SELECT herb_id FROM PrescriptionItem WHERE presc_id = NEW.presc_id))
   LIMIT 1;

  IF v_bad IS NOT NULL THEN
    SET v_msg = CONCAT('R1 配伍禁忌（', v_kind, '）：', v_name, ' 与 ', v_bad, ' 不能同方');
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
  END IF;

  -- R2 毒性药单剂限量
  IF v_tox > 0 AND v_max IS NOT NULL AND NEW.dose_per_dose > v_max THEN
    SET v_msg = CONCAT('R2 毒性药超量：', v_name, ' 单剂上限 ', v_max,
                       ' g，本剂 ', NEW.dose_per_dose, ' g');
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
  END IF;

  -- R5 小计 = 每剂克数 × 剂数 × 单价
  SET NEW.subtotal = ROUND(NEW.dose_per_dose * v_doses * v_price, 2);
END$$
DELIMITER ;

DROP TRIGGER IF EXISTS trg_item_bu;
DELIMITER $$
CREATE TRIGGER trg_item_bu BEFORE UPDATE ON PrescriptionItem
FOR EACH ROW
BEGIN
  DECLARE v_doses INT;
  DECLARE v_price DECIMAL(8,4);
  DECLARE v_tox   TINYINT;
  DECLARE v_max   DECIMAL(6,1);
  DECLARE v_name  VARCHAR(20);
  DECLARE v_msg   VARCHAR(120);

  SELECT doses INTO v_doses FROM Prescription WHERE presc_id = NEW.presc_id;
  SELECT herb_name, price_per_g, toxicity_level, max_dose
    INTO v_name, v_price, v_tox, v_max
    FROM Herb WHERE herb_id = NEW.herb_id;

  IF v_tox > 0 AND v_max IS NOT NULL AND NEW.dose_per_dose > v_max THEN
    SET v_msg = CONCAT('R2 毒性药超量：', v_name, ' 单剂上限 ', v_max, ' g');
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
  END IF;

  SET NEW.subtotal = ROUND(NEW.dose_per_dose * v_doses * v_price, 2);
END$$
DELIMITER ;
