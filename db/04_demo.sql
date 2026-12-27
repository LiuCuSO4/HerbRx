-- =============================================================
--  HerbRx · 04_demo.sql  八幕演示剧本（第 8 幕为复诊提醒）
--  用法：mysql -u root -p --force < db/04_demo.sql
--  带「>>> 预期」的行会故意报错（45000），--force 下不会中断剧本
-- =============================================================
USE herb_rx;
SET @today = CURDATE();

-- ---------------------------------------------------------------
-- 第 1 幕 挂号：陈桂英找张建国主任，今天第 1 号
-- ---------------------------------------------------------------
INSERT INTO Registration(patient_id,doctor_id,visit_date,seq_no,fee)
VALUES ('P0000001','D0001',@today,1,50.00);
SET @reg = LAST_INSERT_ID();
SELECT '第 1 幕 挂号' AS scene, @reg AS reg_id,
       (SELECT CONCAT('第 ',seq_no,' 号') FROM Registration WHERE reg_id=@reg) AS info;

-- ---------------------------------------------------------------
-- 第 2 幕 接诊：舌脉、证型
-- ---------------------------------------------------------------
INSERT INTO Visit(reg_id,tongue,pulse,syndrome,western_dx)
VALUES (@reg,'舌淡红苔薄白','脉弦细','肝阳上亢','高血压 2 级');
SET @visit = LAST_INSERT_ID();
UPDATE Registration SET status='已就诊' WHERE reg_id=@reg;
SELECT '第 2 幕 接诊' AS scene, @visit AS visit_id,
       (SELECT syndrome FROM Visit WHERE visit_id=@visit) AS 证型;

-- ---------------------------------------------------------------
-- 第 3 幕 开方：黄芪 30 / 当归 10 / 甘草 6 / 生姜 3 / 大枣 5，7 剂，代煎
-- ---------------------------------------------------------------
INSERT INTO Prescription(visit_id,doses,decoct_flag,decoct_fee)
VALUES (@visit,7,'1',21.00);
SET @p = LAST_INSERT_ID();
INSERT INTO PrescriptionItem(presc_id,herb_id,dose_per_dose,decoct_type) VALUES
 (@p,'H00022',30.0,'同煎'),
 (@p,'H00011',10.0,'同煎'),
 (@p,'H00001', 6.0,'同煎'),
 (@p,'H00016', 3.0,'后下'),
 (@p,'H00017', 5.0,'同煎');
SELECT '第 3 幕 开方：小计由触发器算' AS scene;
SELECT h.herb_name AS 饮片, i.dose_per_dose AS 每剂克数, i.decoct_type AS 煎法, i.subtotal AS 小计
  FROM PrescriptionItem i JOIN Herb h ON h.herb_id=i.herb_id
 WHERE i.presc_id=@p ORDER BY i.herb_id;

-- ---------------------------------------------------------------
-- 第 4 幕 审方命中禁忌：加甘遂（与方中甘草属十八反）
-- >>> 预期：ERROR 1644 R1 配伍禁忌（十八反）：甘遂 与 甘草 不能同方
-- ---------------------------------------------------------------
INSERT INTO PrescriptionItem(presc_id,herb_id,dose_per_dose) VALUES (@p,'H00002',1.0);

-- 换成毒性超量再试一次：附子 20 g（上限 15 g）
-- >>> 预期：ERROR 1644 R2 毒性药超量：附子 单剂上限 15.0 g，本剂 20.0 g
INSERT INTO PrescriptionItem(presc_id,herb_id,dose_per_dose) VALUES (@p,'H00005',20.0);

-- ---------------------------------------------------------------
-- 第 5 幕 审方通过 + 金额一致性
-- ---------------------------------------------------------------
UPDATE Prescription SET status='已审' WHERE presc_id=@p;
CALL sp_recalc_amount(@p);
SELECT '第 5 幕 审方：明细 + 代煎 = 总额' AS scene;
SELECT presc_id AS 处方, item_total AS 饮片合计, decoct_fee AS 代煎费,
       total_amount AS 应收, diff AS 差额
  FROM v_presc_amount WHERE presc_id=@p;

-- 状态机反例：已审的方子不能直接跳到「已发货」
-- >>> 预期：ERROR 1644 R4 状态不允许这样跳转
UPDATE Prescription SET status='已发货' WHERE presc_id=@p;

-- ---------------------------------------------------------------
-- 第 6 幕 调剂：按有效期先进先出扣批次，并写库存流水
-- ---------------------------------------------------------------
SELECT '第 6 幕 调剂前：甘草两批' AS scene;
SELECT batch_no AS 批号, remain_qty AS 剩余 FROM HerbBatch WHERE herb_id='H00001' ORDER BY expire_date;
CALL sp_dispense(@p,'ZhaoYaoShi');
SELECT '调剂后：只剩最早的批次被扣' AS scene;
SELECT batch_no AS 批号, remain_qty AS 剩余 FROM HerbBatch WHERE herb_id='H00001' ORDER BY expire_date;
SELECT '本单产生的流水' AS scene;
SELECT h.herb_name AS 饮片, b.batch_no AS 批号, s.change_qty AS 变动, s.log_type AS 类型
  FROM StockLog s JOIN HerbBatch b ON b.batch_id=s.batch_id
  JOIN Herb h ON h.herb_id=b.herb_id
 WHERE s.presc_id=@p ORDER BY s.log_id;

-- ---------------------------------------------------------------
-- 第 7 幕 代煎 + 发货 + 状态收尾
-- ---------------------------------------------------------------
INSERT INTO DecoctionBatch(presc_id,machine_no,bags,start_time,end_time,temperature,qc_result)
VALUES (@p,'JD-01',14,NOW(),NOW(),100.0,'合格');
SET @dec = LAST_INSERT_ID();
UPDATE Prescription SET status='已煎' WHERE presc_id=@p;
INSERT INTO Delivery(presc_id,dec_id,receiver,phone,address,tracking_no)
SELECT @p,@dec,pa.patient_name,pa.phone,'顺丰到付',CONCAT('SF',LPAD(@p,8,'0'))
  FROM Prescription p JOIN Visit v ON v.visit_id=p.visit_id
  JOIN Registration r ON r.reg_id=v.reg_id
  JOIN Patient pa ON pa.patient_id=r.patient_id
 WHERE p.presc_id=@p;
UPDATE Prescription SET status='已发货' WHERE presc_id=@p;

SELECT '第 7 幕 全流程结束' AS scene;
SELECT p.presc_id AS 处方, p.status AS 状态, p.total_amount AS 金额,
       d.bags AS 袋数, d.qc_result AS 质检, dl.tracking_no AS 运单
  FROM Prescription p
  LEFT JOIN DecoctionBatch d ON d.presc_id=p.presc_id
  LEFT JOIN Delivery dl ON dl.presc_id=p.presc_id
 WHERE p.presc_id=@p;

-- ---------------------------------------------------------------
-- 第 8 幕 复诊提醒：约定 3 天后复诊，进 v_followup_due 待回访
-- ---------------------------------------------------------------
INSERT INTO FollowUp(visit_id, next_date, note)
VALUES (@visit, DATE_ADD(CURDATE(), INTERVAL 3 DAY), '按期复诊，继续调理');
SELECT '第 8 幕 复诊提醒：7 天内待回访' AS scene;
SELECT patient_name AS 患者, doctor_name AS 医师, next_date AS 复诊日期,
       days_left AS 剩余天数, note AS 医嘱
  FROM v_followup_due
 WHERE visit_id = @visit;
