#!/bin/bash
sudo dnf update -y
sudo dnf install -y python3-pip
sudo pip3 install flask pymysql boto3

mkdir -p /opt/rdsapp
cat >/opt/rdsapp/app.py <<'PY'
import json
import os
import boto3
import pymysql
from flask import Flask, request

REGION = os.environ.get("AWS_REGION", "us-east-1")
SECRET_ID = os.environ.get("SECRET_ID", "chewbacca/rds/mysql")

secrets = boto3.client("secretsmanager", region_name=REGION)

def get_db_creds():
    resp = secrets.get_secret_value(SecretId=SECRET_ID)
    s = json.loads(resp["SecretString"])
    # When you use "Credentials for RDS database", AWS usually stores:
    # username, password, host, port, dbname (sometimes)
    return s

def get_conn():
    c = get_db_creds()
    host = c["host"]
    user = c["username"]
    password = c["password"]
    port = int(c.get("port", 3306))
    db = c.get("dbname", "labdb")  # we'll create this if it doesn't exist
    return pymysql.connect(host=host, user=user, password=password, port=port, database=db, autocommit=True)

app = Flask(__name__)

@app.route("/")
def home():
    return """
    <h2>EC2 → RDS Notes App</h2>
    <p>POST /add?note=hello</p>
    <p>GET /list</p>
    """

@app.route("/init")
def init_db():
    c = get_db_creds()
    host = c["host"]
    user = c["username"]
    password = c["password"]
    port = int(c.get("port", 3306))

    # connect without specifying a DB first
    conn = pymysql.connect(host=host, user=user, password=password, port=port, autocommit=True)
    cur = conn.cursor()
    cur.execute("CREATE DATABASE IF NOT EXISTS labdb;")
    cur.execute("USE labdb;")
    cur.execute("""
        CREATE TABLE IF NOT EXISTS notes (
            id INT AUTO_INCREMENT PRIMARY KEY,
            note VARCHAR(255) NOT NULL
        );
    """)
    cur.close()
    conn.close()
    return "Initialized labdb + notes table."

@app.route("/add", methods=["POST", "GET"])
def add_note():
    note = request.args.get("note", "").strip()
    if not note:
        return "Missing note param. Try: /add?note=hello", 400
    conn = get_conn()
    cur = conn.cursor()
    cur.execute("INSERT INTO notes(note) VALUES(%s);", (note,))
    cur.close()
    conn.close()
    return f"Inserted note: {note}"

@app.route("/list")
def list_notes():
    conn = get_conn()
    cur = conn.cursor()
    cur.execute("SELECT id, note FROM notes ORDER BY id DESC;")
    rows = cur.fetchall()
    cur.close()
    conn.close()
    out = "<h3>Notes</h3><ul>"
    for r in rows:
        out += f"<li>{r[0]}: {r[1]}</li>"
    out += "</ul>"
    return out

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=80)
PY

cat >/etc/systemd/system/rdsapp.service <<'SERVICE'
[Unit]
Description=EC2 to RDS Notes App
After=network.target

[Service]
WorkingDirectory=/opt/rdsapp
Environment=SECRET_ID=chewbacca/rds/mysql
ExecStart=/usr/bin/python3 /opt/rdsapp/app.py
Restart=always

[Install]
WantedBy=multi-user.target
SERVICE

sudo systemctl daemon-reload
sudo systemctl enable rdsapp
sudo systemctl start rdsapp



# 1. Install CloudWatch Agent using dnf
dnf install -y amazon-cloudwatch-agent

# 2. Setup the connectivity log file
LOG_FILE="/var/log/rds-connectivity.log"
touch $LOG_FILE

# 3. Create the CloudWatch Agent config
# This monitors the log file and creates a log group
cat <<EOF > /opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json
{
  "agent": {
    "run_as_user": "root"
  },
  "logs": {
    "logs_collected": {
      "files": {
        "collect_list": [
          {
            "file_path": "$LOG_FILE",
            "log_group_name": "/aws/ec2/chewbacca-rds-app",
            "log_stream_name": "{instance_id}",
            "retention_in_days": 7
          }
        ]
      }
    }
  }
}
EOF

# 4. Initialize and start the agent
/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
-a fetch-config -m ec2 -s -c file:/opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json

# 5. RDS Connectivity Monitoring Script
REGION_NAME="us-east-1"
RDS_HOST=$(aws ssm get-parameter --name "/lab/db/endpoint" --query "Parameter.Value" --output text --region $REGION_NAME)
RDS_PORT=$(aws ssm get-parameter --name "/lab/db/port" --query "Parameter.Value" --output text --region $REGION_NAME)

cat <<EOF > /usr/local/bin/check-connectivity.sh
#!/bin/bash
while true; do
  # Attempt to open a TCP connection to the RDS port
  if ! timeout 2 bash -c "</dev/tcp/$RDS_HOST/$RDS_PORT" 2>/dev/null; then
    echo "\$(date '+%Y-%m-%d %H:%M:%S') - ERROR: Connection failed to $RDS_HOST" >> $LOG_FILE
  fi
  sleep 60
done
EOF

sudo chmod +x /usr/local/bin/check-connectivity.sh

# 6. Create systemd service to run the monitoring script
cat <<EOF > /etc/systemd/system/check-connectivity.service
[Unit]
Description=RDS Connectivity Check Service
After=network.target amazon-cloudwatch-agent.service

[Service]
Type=simple
Environment="LOG_FILE=/var/log/rds-connectivity.log"
Environment="RDS_HOST=$RDS_HOST"
Environment="RDS_PORT=$RDS_PORT"
ExecStart=/usr/local/bin/check-connectivity.sh
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

# 7. Enable and start the service
sudo systemctl daemon-reload
sudo systemctl enable check-connectivity.service
sudo systemctl start check-connectivity.service
