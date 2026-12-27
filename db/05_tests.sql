-- =============================================================
--  HerbRx · 05_tests.sql  规则自测（反向用例为主）
--  用法：mysql -u root -p --force < db/05_tests.sql
--  每段前面写「预期」，跑完对照 ERROR 号就知道规则有没有生效
-- =============================================================
USE herb_rx;
SET @today = CURDATE();

-- 造一个干净的挂号 + 接诊，供后面反复用
INSERT INTO Registration(patient_id,doctor_id,visit_date,seq_no,fee)
VALUES ('P0000003','D0002',@today,99,30.00);
SET @reg = LAST_INSERT_ID();
INSERT INTO Visit(reg_id,syndrome) VALUES (@reg,'气虚');
SET @visit = LAST_INSERT_ID();

-- ---------- T1 正常方：五条规则都不该报错 ----------
INSERT INTO Prescription(visit_id,doses,decoct_flag,decoct_fee) VALUES (@visit,7,'0',0);
SET @p1 = LAST_INSERT_ID();
INSERT INTO PrescriptionItem(presc_id,herb_id,dose_per_dose) VALUES
 (@p1,'H00008',10.0),(@p1,'H00009',10.0),(@p1,'H00010',15.0);
UPDATE Prescription SET status='已审' WHERE presc_id=@p1;
CALL sp_recalc_amount(@p1);
SELECT 'T1 正常方' AS test, total_amount AS 金额, diff AS 差额
  FROM v_presc_amount WHERE presc_id=@p1;

-- ---------- T2 R1：甘草 + 甘遂（十八反）----------
-- 预期 ERROR 1644 R1 配伍禁忌（十八反）
INSERT INTO Prescription(visit_id,doses) VALUES (@visit,3);
SET @p2 = LAST_INSERT_ID();
INSERT INTO PrescriptionItem(presc_id,herb_id,dose_per_dose) VALUES (@p2,'H00001',6.0);
INSERT INTO PrescriptionItem(presc_id,herb_id,dose_per_dose) VALUES (@p2,'H00002',1.0);

-- ---------- T3 R1：丁香 + 郁金（十九畏）----------
-- 预期 ERROR 1644 R1 配伍禁忌（十九畏）
INSERT INTO Prescription(visit_id,doses) VALUES (@visit,3);
SET @p3 = LAST_INSERT_ID();
INSERT INTO PrescriptionItem(presc_id,herb_id,dose_per_dose) VALUES (@p3,'H00003',3.0);
INSERT INTO PrescriptionItem(presc_id,herb_id,dose_per_dose) VALUES (@p3,'H00004',9.0);

-- ---------- T4 R2：细辛 3 g 恰好等于上限应通过，3.5 g 应被拒 ----------
-- 预期：第一条成功；第二条 ERROR 1644 R2 毒性药超量
INSERT INTO Prescription(visit_id,doses) VALUES (@visit,3);
SET @p4 = LAST_INSERT_ID();
INSERT INTO PrescriptionItem(presc_id,herb_id,dose_per_dose) VALUES (@p4,'H00006',3.0);
INSERT INTO PrescriptionItem(presc_id,herb_id,dose_per_dose) VALUES (@p4,'H00006',3.5);

-- ---------- T5 R4：待审直接跳「已煎」----------
-- 预期 ERROR 1644 R4 状态不允许这样跳转
UPDATE Prescription SET status='已煎' WHERE presc_id=@p1;

-- ---------- T6 R4：已调剂不能倒回「待审」----------
-- 预期 ERROR 1644 R4
UPDATE Prescription SET status='待审' WHERE presc_id=@p1;

-- ---------- T7 R3：库存不足要整单回滚 ----------
-- 预期 ERROR 1644 R3 库存不足：人参 需 700.0 g，可用 200.0 g，整单回滚
INSERT INTO Prescription(visit_id,doses) VALUES (@visit,7);
SET @p5 = LAST_INSERT_ID();
INSERT INTO PrescriptionItem(presc_id,herb_id,dose_per_dose) VALUES (@p5,'H00008',100.0);
UPDATE Prescription SET status='已审' WHERE presc_id=@p5;
CALL sp_dispense(@p5,'tester');
-- 调剂失败后：状态仍是已审，库存一点没动
SELECT 'T7 回滚后' AS test, status AS 状态 FROM Prescription WHERE presc_id=@p5;
SELECT 'T7 人参库存应与入库相同' AS test, SUM(remain_qty) AS 库存 FROM HerbBatch WHERE herb_id='H00008';

-- ---------- T8 金额：故意把总额改错，视图应报差额 ----------
UPDATE Prescription SET total_amount = total_amount + 1 WHERE presc_id=@p1;
SELECT 'T8 篡改 1 元后' AS test, total_amount AS 总额, diff AS 差额
  FROM v_presc_amount WHERE presc_id=@p1;
UPDATE Prescription SET total_amount = total_amount - 1 WHERE presc_id=@p1;

-- ---------- T9 约束：成绩式非法值应被 CHECK 拦下 ----------
-- 预期 ERROR 3819 Check constraint 'ck_item_dose' is violated
INSERT INTO PrescriptionItem(presc_id,herb_id,dose_per_dose) VALUES (@p1,'H00001',-5.0);

-- ---------- T10 约束：同医同日重复号序 ----------
-- 预期 ERROR 1062 Duplicate entry ... for key 'uk_reg_seq'
INSERT INTO Registration(patient_id,doctor_id,visit_date,seq_no,fee)
VALUES ('P0000005','D0002',@today,99,30.00);

-- ---------- T11 复诊提醒：同一接诊只能约定一次 ----------
-- 第一条成功；第二条预期 ERROR 1062 ... uk_follow_visit
INSERT INTO FollowUp(visit_id, next_date, note)
VALUES (@visit, DATE_ADD(CURDATE(), INTERVAL 3 DAY), '三天后复诊');
SELECT 'T11 复诊约定进视图' AS test, COUNT(*) AS 到期条数
  FROM v_followup_due WHERE visit_id = @visit;
INSERT INTO FollowUp(visit_id, next_date) VALUES (@visit, DATE_ADD(CURDATE(), INTERVAL 5 DAY));

-- ---------- T12 复诊状态：标记「已提醒」后不再出现在待回访视图 ----------
UPDATE FollowUp SET remind_status='已提醒' WHERE visit_id=@visit;
SELECT 'T12 标记已提醒后' AS test, COUNT(*) AS 仍待回访
  FROM v_followup_due WHERE visit_id = @visit;

-- ---------- T13 复诊状态：非法状态被 CHECK 拦下 ----------
-- 预期 ERROR 3819 Check constraint 'ck_follow_status' is violated
UPDATE FollowUp SET remind_status='乱写' WHERE visit_id=@visit;
