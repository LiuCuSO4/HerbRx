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

-- ---------------------------------------------------------------
-- R4 状态机：处方状态只能按顺序往前走，不能跳级
-- ---------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_presc_bu;
DELIMITER $$
CREATE TRIGGER trg_presc_bu BEFORE UPDATE ON Prescription
FOR EACH ROW
BEGIN
  IF NEW.status <> OLD.status THEN
    IF NOT (
         (OLD.status = '待审'   AND NEW.status IN ('已审','已退'))
      OR (OLD.status = '已审'   AND NEW.status IN ('已调剂','已退'))
      OR (OLD.status = '已调剂' AND NEW.status IN ('已煎','已退'))
      OR (OLD.status = '已煎'   AND NEW.status IN ('已发货','已退'))
      OR (OLD.status = '已发货' AND NEW.status = '已退')
    ) THEN
      SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'R4 状态不允许这样跳转，只能 待审→已审→已调剂→已煎→已发货';
    END IF;
  END IF;
END$$
DELIMITER ;

-- ---------------------------------------------------------------
-- R3 调剂：事务内按有效期先后扣批次，任一不足则整单回滚
-- ---------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_dispense;
DELIMITER $$
CREATE PROCEDURE sp_dispense(IN p_presc BIGINT, IN p_operator VARCHAR(20))
BEGIN
  DECLARE v_status VARCHAR(6);
  DECLARE v_doses  INT;
  DECLARE v_herb   CHAR(6);
  DECLARE v_name   VARCHAR(20);
  DECLARE v_need   DECIMAL(12,1);
  DECLARE v_avail  DECIMAL(12,1);
  DECLARE v_batch  BIGINT;
  DECLARE v_remain DECIMAL(10,1);
  DECLARE v_take   DECIMAL(10,1);
  DECLARE v_done   INT DEFAULT 0;
  DECLARE v_msg    VARCHAR(120);

  DECLARE cur_item CURSOR FOR
    SELECT i.herb_id, i.dose_per_dose * p.doses
      FROM PrescriptionItem i JOIN Prescription p ON p.presc_id = i.presc_id
     WHERE i.presc_id = p_presc;
  DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;

  START TRANSACTION;

  SELECT status, doses INTO v_status, v_doses
    FROM Prescription WHERE presc_id = p_presc FOR UPDATE;
  IF v_status IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'R0 处方不存在';
  END IF;
  IF v_status <> '已审' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'R4 只有「已审」的处方才能调剂';
  END IF;

  OPEN cur_item;
  read_item: LOOP
    SET v_done = 0;
    FETCH cur_item INTO v_herb, v_need;
    IF v_done = 1 THEN LEAVE read_item; END IF;

    SELECT herb_name INTO v_name FROM Herb WHERE herb_id = v_herb;

    -- 先算可用量，不足直接整单回滚（比扣到一半再报错更干净）
    SELECT COALESCE(SUM(remain_qty),0) INTO v_avail
      FROM HerbBatch
     WHERE herb_id = v_herb AND remain_qty > 0 AND expire_date > CURDATE();
    IF v_avail < v_need THEN
      SET v_msg = CONCAT('R3 库存不足：', v_name, ' 需 ', v_need,
                         ' g，可用 ', v_avail, ' g，整单回滚');
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    -- 按有效期升序逐批扣减（FIFO）
    SET v_batch = NULL;
    WHILE v_need > 0 DO
      SET v_batch = NULL;
      SELECT batch_id, remain_qty INTO v_batch, v_remain
        FROM HerbBatch
       WHERE herb_id = v_herb AND remain_qty > 0 AND expire_date > CURDATE()
       ORDER BY expire_date, batch_id
       LIMIT 1;
      IF v_batch IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'R3 库存不足（并发扣减冲突），整单回滚';
      END IF;

      SET v_take = LEAST(v_need, v_remain);
      UPDATE HerbBatch SET remain_qty = remain_qty - v_take WHERE batch_id = v_batch;
      INSERT INTO StockLog(batch_id, change_qty, log_type, presc_id, operator)
        VALUES (v_batch, -v_take, '调剂', p_presc, p_operator);
      SET v_need = v_need - v_take;
    END WHILE;
  END LOOP;
  CLOSE cur_item;

  UPDATE Prescription SET status = '已调剂' WHERE presc_id = p_presc;
  COMMIT;
END$$
DELIMITER ;

-- ---------------------------------------------------------------
-- R5 汇总：明细小计求和 + 代煎费 = 处方总额
-- ---------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_recalc_amount;
DELIMITER $$
CREATE PROCEDURE sp_recalc_amount(IN p_presc BIGINT)
BEGIN
  UPDATE Prescription p
     SET p.total_amount = COALESCE(
           (SELECT SUM(subtotal) FROM PrescriptionItem WHERE presc_id = p_presc), 0)
         + p.decoct_fee
   WHERE p.presc_id = p_presc;
END$$
DELIMITER ;

-- ---------------------------------------------------------------
-- 三个视图：金额对账 / 近效期预警 / 当天煎药单
-- ---------------------------------------------------------------
CREATE OR REPLACE VIEW v_presc_amount AS
SELECT p.presc_id,
       p.status,
       COALESCE(SUM(i.subtotal), 0)                     AS item_total,
       p.decoct_fee,
       p.total_amount,
       p.total_amount - (COALESCE(SUM(i.subtotal),0) + p.decoct_fee) AS diff
  FROM Prescription p
  LEFT JOIN PrescriptionItem i ON i.presc_id = p.presc_id
 GROUP BY p.presc_id, p.status, p.decoct_fee, p.total_amount;

CREATE OR REPLACE VIEW v_herb_near_expire AS
SELECT b.batch_id, h.herb_name, b.batch_no, b.remain_qty, b.expire_date,
       DATEDIFF(b.expire_date, CURDATE()) AS days_left
  FROM HerbBatch b JOIN Herb h ON h.herb_id = b.herb_id
 WHERE b.remain_qty > 0 AND b.expire_date <= DATE_ADD(CURDATE(), INTERVAL 90 DAY)
 ORDER BY b.expire_date;

CREATE OR REPLACE VIEW v_daily_decoct AS
SELECT p.presc_id, p.decoct_flag, p.doses,
       SUM(CASE WHEN i.decoct_type = '先煎' THEN 1 ELSE 0 END) AS 先煎味数,
       SUM(CASE WHEN i.decoct_type = '后下' THEN 1 ELSE 0 END) AS 后下味数,
       COUNT(*) AS 药味数
  FROM Prescription p JOIN PrescriptionItem i ON i.presc_id = p.presc_id
 WHERE DATE(p.created_at) = CURDATE()
 GROUP BY p.presc_id, p.decoct_flag, p.doses;
