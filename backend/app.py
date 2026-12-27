# -*- coding: utf-8 -*-
"""HerbRx 后端：Flask + PyMySQL。

设计原则：业务规则尽量压在数据库里（触发器 / 存储过程 / 约束），
后端只负责「按顺序调用 + 把数据库的中文报错原样透给用户」。
"""
import os
import pymysql
from flask import (Flask, flash, jsonify, redirect, render_template,
                   request, url_for)

import db

BASE = os.path.dirname(os.path.abspath(__file__))
app = Flask(__name__,
            template_folder=os.path.join(BASE, "..", "web", "templates"),
            static_folder=os.path.join(BASE, "..", "web", "static"))
app.secret_key = "herbrx-demo-key"


def db_error(e):
    """把 MySQL 的 45000 自定义错误转成人话。"""
    if isinstance(e, pymysql.err.MySQLError) and e.args:
        if len(e.args) >= 2:
            return str(e.args[1]).split("\n")[0]
        return str(e.args[0])
    return str(e)


# --------------------------------------------------------------- 工作台
@app.route("/")
def index():
    stat = db.query_one("""
        SELECT (SELECT COUNT(*) FROM Patient)      AS patients,
               (SELECT COUNT(*) FROM Registration) AS regs,
               (SELECT COUNT(*) FROM Prescription) AS prescs,
               (SELECT COUNT(*) FROM Herb)         AS herbs
    """)
    todo = db.query("""
        SELECT p.presc_id, p.status, p.total_amount, pa.patient_name, d.doctor_name
          FROM Prescription p
          JOIN Visit v        ON v.visit_id = p.visit_id
          JOIN Registration r ON r.reg_id = v.reg_id
          JOIN Patient pa     ON pa.patient_id = r.patient_id
          JOIN Doctor d       ON d.doctor_id = r.doctor_id
         WHERE p.status IN ('待审','已审','已调剂')
         ORDER BY p.presc_id DESC LIMIT 10
    """)
    warn = db.query("""
        SELECT h.herb_name, b.batch_no, b.remain_qty, b.expire_date,
               DATEDIFF(b.expire_date, CURDATE()) AS days_left
          FROM HerbBatch b JOIN Herb h ON h.herb_id = b.herb_id
         WHERE b.remain_qty > 0 AND b.expire_date <= DATE_ADD(CURDATE(), INTERVAL 90 DAY)
         ORDER BY b.expire_date LIMIT 6
    """)
    due = db.query("""SELECT * FROM v_followup_due
                       ORDER BY days_left, follow_id LIMIT 6""")
    return render_template("index.html", stat=stat, todo=todo, warn=warn, due=due)


# --------------------------------------------------------------- 患者
@app.route("/patients")
def patients():
    kw = request.args.get("kw", "").strip()
    if kw:
        rows = db.query("""SELECT * FROM Patient
                            WHERE patient_name LIKE %s OR patient_id LIKE %s
                            ORDER BY patient_id""", (f"%{kw}%", f"%{kw}%"))
    else:
        rows = db.query("SELECT * FROM Patient ORDER BY patient_id")
    return render_template("patients.html", rows=rows, kw=kw)


@app.route("/patients/new", methods=["POST"])
def patient_new():
    pid = request.form.get("patient_id", "").strip()
    name = request.form.get("patient_name", "").strip()
    sex = request.form.get("sex", "男")
    birth = request.form.get("birth") or None
    phone = request.form.get("phone") or None
    const = request.form.get("constitution") or None
    if not pid or not name:
        flash("患者编号和姓名必填", "err")
        return redirect(url_for("patients"))
    try:
        db.execute("""INSERT INTO Patient(patient_id,patient_name,sex,birth,phone,constitution)
                      VALUES (%s,%s,%s,%s,%s,%s)""", (pid, name, sex, birth, phone, const))
        flash(f"已建档：{pid} {name}", "ok")
    except Exception as e:
        flash(f"建档失败：{db_error(e)}", "err")
    return redirect(url_for("patients"))


# --------------------------------------------------------------- 挂号
@app.route("/register", methods=["GET", "POST"])
def register():
    if request.method == "POST":
        try:
            pid = request.form["patient_id"]
            did = request.form["doctor_id"]
            date = request.form.get("visit_date") or None
            # 序号在同医生同日次里自动 +1
            row = db.query_one("""SELECT COALESCE(MAX(seq_no),0)+1 AS nxt FROM Registration
                                   WHERE doctor_id=%s AND visit_date=COALESCE(%s,CURDATE())""",
                               (did, date))
            fee = db.query_one("SELECT reg_fee FROM Doctor WHERE doctor_id=%s", (did,))["reg_fee"]
            rid = db.execute("""INSERT INTO Registration(patient_id,doctor_id,visit_date,seq_no,fee)
                                VALUES (%s,%s,COALESCE(%s,CURDATE()),%s,%s)""",
                             (pid, did, date, row["nxt"], fee))
            flash(f"挂号成功，序号 {row['nxt']}，请接诊", "ok")
            return redirect(url_for("visit_new", reg_id=rid))
        except Exception as e:
            flash(f"挂号失败：{db_error(e)}", "err")
            return redirect(url_for("register"))
    return render_template("register.html",
                           pats=db.query("SELECT * FROM Patient ORDER BY patient_id"),
                           docs=db.query("""SELECT d.*, dp.dept_name FROM Doctor d
                                            JOIN Dept dp ON dp.dept_id=d.dept_id
                                            WHERE d.is_active=1 ORDER BY d.doctor_id"""))


@app.route("/api/registrations")
def api_registrations():
    rows = db.query("""
        SELECT r.reg_id, r.visit_date, r.seq_no, r.fee, r.status,
               pa.patient_name, d.doctor_name
          FROM Registration r
          JOIN Patient pa ON pa.patient_id = r.patient_id
          JOIN Doctor d   ON d.doctor_id  = r.doctor_id
         ORDER BY r.reg_id DESC LIMIT 12
    """)
    for r in rows:
        r["visit_date"] = r["visit_date"].isoformat()
        r["fee"] = float(r["fee"])
    return jsonify(rows)


# --------------------------------------------------------------- 接诊
@app.route("/visit/<int:reg_id>", methods=["GET", "POST"])
def visit_new(reg_id):
    reg = db.query_one("""
        SELECT r.*, pa.patient_name, pa.sex, pa.constitution, pa.allergy_note, d.doctor_name
          FROM Registration r
          JOIN Patient pa ON pa.patient_id = r.patient_id
          JOIN Doctor d   ON d.doctor_id  = r.doctor_id
         WHERE r.reg_id = %s""", (reg_id,))
    if not reg:
        flash("挂号记录不存在", "err")
        return redirect(url_for("index"))
    if request.method == "POST":
        try:
            vid = db.execute("""INSERT INTO Visit(reg_id,tongue,pulse,syndrome,western_dx)
                                VALUES (%s,%s,%s,%s,%s)""",
                             (reg_id, request.form.get("tongue"), request.form.get("pulse"),
                              request.form.get("syndrome"), request.form.get("western_dx")))
            db.execute("UPDATE Registration SET status='已就诊' WHERE reg_id=%s", (reg_id,))
            return redirect(url_for("presc_new", visit_id=vid))
        except Exception as e:
            flash(f"接诊失败：{db_error(e)}", "err")
    return render_template("visit.html", reg=reg)


# --------------------------------------------------------------- 开方
@app.route("/prescription/new/<int:visit_id>")
def presc_new(visit_id):
    v = db.query_one("""SELECT v.*, pa.patient_name, pa.allergy_note
                          FROM Visit v JOIN Registration r ON r.reg_id=v.reg_id
                          JOIN Patient pa ON pa.patient_id=r.patient_id
                         WHERE v.visit_id=%s""", (visit_id,))
    herbs = db.query("""SELECT herb_id,herb_name,price_per_g,toxicity_level,max_dose
                          FROM Herb ORDER BY herb_id""")
    return render_template("presc_new.html", v=v, herbs=herbs)


@app.route("/api/prescriptions", methods=["POST"])
def api_create_presc():
    """一次事务里建处方 + 逐味加明细；任一味被触发器拦下就整体回滚。"""
    data = request.get_json(force=True)
    items = [i for i in data.get("items", []) if i.get("herb_id") and float(i.get("dose") or 0) > 0]
    if not items:
        return jsonify(ok=False, msg="至少要加一味药"), 400
    conn = db.get_conn()
    conn.autocommit(False)
    try:
        with conn.cursor() as cur:
            cur.execute("""INSERT INTO Prescription(visit_id,doses,decoct_flag,decoct_fee)
                           VALUES (%s,%s,%s,%s)""",
                        (data["visit_id"], data.get("doses", 7),
                         data.get("decoct_flag", "1"), data.get("decoct_fee", 0)))
            pid = cur.lastrowid
            for it in items:
                cur.execute("""INSERT INTO PrescriptionItem(presc_id,herb_id,dose_per_dose,decoct_type)
                               VALUES (%s,%s,%s,%s)""",
                            (pid, it["herb_id"], it["dose"], it.get("decoct_type", "同煎")))
            cur.execute("CALL sp_recalc_amount(%s)", (pid,))
        conn.commit()
        return jsonify(ok=True, presc_id=pid)
    except Exception as e:
        conn.rollback()
        return jsonify(ok=False, msg=db_error(e)), 400
    finally:
        conn.close()


@app.route("/prescription/<int:pid>")
def presc_detail(pid):
    p = db.query_one("""
        SELECT p.*, pa.patient_name, pa.sex, pa.allergy_note, d.doctor_name, v.syndrome
          FROM Prescription p
          JOIN Visit v        ON v.visit_id = p.visit_id
          JOIN Registration r ON r.reg_id   = v.reg_id
          JOIN Patient pa     ON pa.patient_id = r.patient_id
          JOIN Doctor d       ON d.doctor_id   = r.doctor_id
         WHERE p.presc_id=%s""", (pid,))
    items = db.query("""SELECT i.*, h.herb_name, h.price_per_g, h.toxicity_level
                          FROM PrescriptionItem i JOIN Herb h ON h.herb_id=i.herb_id
                         WHERE i.presc_id=%s ORDER BY i.herb_id""", (pid,))
    chk = db.query_one("SELECT * FROM v_presc_amount WHERE presc_id=%s", (pid,))
    dec = db.query("SELECT * FROM DecoctionBatch WHERE presc_id=%s ORDER BY dec_id DESC", (pid,))
    logs = db.query("""SELECT s.*, b.batch_no, h.herb_name
                         FROM StockLog s JOIN HerbBatch b ON b.batch_id=s.batch_id
                         JOIN Herb h ON h.herb_id=b.herb_id
                        WHERE s.presc_id=%s ORDER BY s.log_id""", (pid,))
    follow = db.query_one("SELECT * FROM FollowUp WHERE visit_id=%s", (p["visit_id"],))
    return render_template("presc_detail.html", p=p, items=items, chk=chk,
                           dec=dec, logs=logs, follow=follow)


@app.route("/api/prescription/<int:pid>/audit", methods=["POST"])
def api_audit(pid):
    try:
        db.execute("UPDATE Prescription SET status='已审' WHERE presc_id=%s", (pid,))
        db.call("sp_recalc_amount", (pid,))
        return jsonify(ok=True, msg="审方通过")
    except Exception as e:
        return jsonify(ok=False, msg=db_error(e)), 400


@app.route("/api/prescription/<int:pid>/dispense", methods=["POST"])
def api_dispense(pid):
    try:
        db.call("sp_dispense", (pid, "ZhaoYaoShi"))
        return jsonify(ok=True, msg="调剂完成，库存已按批号扣减")
    except Exception as e:
        return jsonify(ok=False, msg=db_error(e)), 400


@app.route("/api/prescription/<int:pid>/decoct", methods=["POST"])
def api_decoct(pid):
    """已调剂 → 已煎：建代煎批次并质检合格。"""
    try:
        doses = db.query_one("SELECT doses FROM Prescription WHERE presc_id=%s", (pid,))["doses"]
        bags = int(request.json.get("bags") or doses * 2) if request.is_json else doses * 2
        db.execute("""INSERT INTO DecoctionBatch(presc_id,machine_no,bags,start_time,end_time,
                                                 temperature,qc_result)
                      VALUES (%s,%s,%s,NOW(),NOW(),%s,'合格')""",
                   (pid, "JD-01", bags, 100.0))
        db.execute("UPDATE Prescription SET status='已煎' WHERE presc_id=%s", (pid,))
        return jsonify(ok=True, msg=f"代煎完成，{bags} 袋，质检合格")
    except Exception as e:
        return jsonify(ok=False, msg=db_error(e)), 400


@app.route("/api/prescription/<int:pid>/deliver", methods=["POST"])
def api_deliver(pid):
    try:
        p = db.query_one("""SELECT p.presc_id, pa.patient_name, pa.phone, p.decoct_flag
                              FROM Prescription p JOIN Visit v ON v.visit_id=p.visit_id
                              JOIN Registration r ON r.reg_id=v.reg_id
                              JOIN Patient pa ON pa.patient_id=r.patient_id
                             WHERE p.presc_id=%s""", (pid,))
        dec = db.query_one("""SELECT dec_id FROM DecoctionBatch
                               WHERE presc_id=%s AND qc_result='合格'
                               ORDER BY dec_id DESC LIMIT 1""", (pid,))
        db.execute("""INSERT INTO Delivery(presc_id,dec_id,receiver,phone,address,tracking_no)
                      VALUES (%s,%s,%s,%s,%s,%s)
                      ON DUPLICATE KEY UPDATE status='已发货', tracking_no=VALUES(tracking_no)""",
                   (pid, dec["dec_id"] if dec else None, p["patient_name"], p["phone"],
                    "门诊自提" if not p["decoct_flag"] == "1" else "顺丰到付",
                    f"SF{pid:08d}"))
        db.execute("UPDATE Prescription SET status='已发货' WHERE presc_id=%s", (pid,))
        return jsonify(ok=True, msg="已生成配送单并发货")
    except Exception as e:
        return jsonify(ok=False, msg=db_error(e)), 400


# --------------------------------------------------------------- 库存
@app.route("/herbs")
def herbs():
    rows = db.query("""
        SELECT h.herb_id, h.herb_name, h.price_per_g, h.toxicity_level, h.max_dose,
               COALESCE(SUM(b.remain_qty),0) AS stock,
               MIN(CASE WHEN b.remain_qty>0 THEN b.expire_date END) AS next_expire
          FROM Herb h LEFT JOIN HerbBatch b ON b.herb_id=h.herb_id
         GROUP BY h.herb_id, h.herb_name, h.price_per_g, h.toxicity_level, h.max_dose
         ORDER BY h.herb_id
    """)
    batches = db.query("""
        SELECT b.*, h.herb_name FROM HerbBatch b JOIN Herb h ON h.herb_id=b.herb_id
         WHERE b.remain_qty>0 ORDER BY b.expire_date LIMIT 30
    """)
    return render_template("herbs.html", rows=rows, batches=batches)


# --------------------------------------------------------------- 复诊提醒
@app.route("/followups")
def followups():
    due = db.query("""SELECT * FROM v_followup_due
                       ORDER BY days_left, follow_id""")
    rows = db.query("""
        SELECT f.follow_id, f.visit_id, f.next_date, f.remind_status, f.note,
               DATEDIFF(f.next_date, CURDATE()) AS days_left,
               pa.patient_id, pa.patient_name, pa.phone, d.doctor_name
          FROM FollowUp f
          JOIN Visit v        ON v.visit_id = f.visit_id
          JOIN Registration r ON r.reg_id   = v.reg_id
          JOIN Patient pa     ON pa.patient_id = r.patient_id
          JOIN Doctor d       ON d.doctor_id   = r.doctor_id
         ORDER BY f.next_date, f.follow_id
    """)
    # 还没约定过复诊的接诊记录，供新增表单选择
    visits = db.query("""
        SELECT v.visit_id, v.syndrome, r.visit_date, pa.patient_id, pa.patient_name
          FROM Visit v
          JOIN Registration r ON r.reg_id = v.reg_id
          JOIN Patient pa     ON pa.patient_id = r.patient_id
         WHERE NOT EXISTS (SELECT 1 FROM FollowUp f WHERE f.visit_id = v.visit_id)
         ORDER BY v.visit_id DESC LIMIT 30
    """)
    return render_template("followups.html", due=due, rows=rows, visits=visits)


@app.route("/api/followup/new", methods=["POST"])
def api_followup_new():
    data = request.get_json(silent=True) or {}
    visit_id = data.get("visit_id")
    next_date = (data.get("next_date") or "").strip()
    note = (data.get("note") or "").strip() or None
    if not visit_id or not next_date:
        return jsonify(ok=False, msg="请选择接诊记录并填写复诊日期"), 400
    try:
        db.execute("""INSERT INTO FollowUp(visit_id, next_date, note)
                      VALUES (%s, %s, %s)""", (int(visit_id), next_date, note))
        return jsonify(ok=True, msg="已约定复诊")
    except Exception as e:
        if getattr(e, "args", [None])[0] == 1062:
            return jsonify(ok=False, msg="该接诊已约定过复诊（UNIQUE(visit_id)）"), 400
        return jsonify(ok=False, msg=db_error(e)), 400


@app.route("/api/followup/<int:fid>/status", methods=["POST"])
def api_followup_status(fid):
    data = request.get_json(silent=True) or {}
    status = data.get("status")
    if status not in ("待提醒", "已提醒", "已复诊", "已取消"):
        return jsonify(ok=False, msg="非法的复诊状态"), 400
    try:
        row = db.query_one("SELECT follow_id FROM FollowUp WHERE follow_id=%s", (fid,))
        if not row:
            return jsonify(ok=False, msg="复诊记录不存在"), 404
        db.execute("UPDATE FollowUp SET remind_status=%s WHERE follow_id=%s",
                   (status, fid))
        return jsonify(ok=True, msg=f"复诊状态已改为「{status}」")
    except Exception as e:
        return jsonify(ok=False, msg=db_error(e)), 400


@app.errorhandler(500)
def on_500(e):
    return render_template("error.html", msg="服务器内部错误，请看控制台日志"), 500


if __name__ == "__main__":
    app.run(host="127.0.0.1", port=5000, debug=True)
