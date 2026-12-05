#!/usr/bin/env bash
set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")" && pwd)"
SERVICE_NAME="gh-mirror"
PORT="8443"
RUN_USER="$(whoami)"

echo ">>> 应用目录: ${APP_DIR}"
echo ">>> 运行用户: ${RUN_USER}"
echo ">>> 监听端口: ${PORT}"

# 1. 确认 worker.js 存在
if [ ! -f "${APP_DIR}/worker.js" ]; then
  echo "[ERROR] 未找到 ${APP_DIR}/worker.js，请先把 worker.js 放入该目录。" >&2
  exit 1
fi

# 2. 生成 wrangler.json（如果不存在）
if [ ! -f "${APP_DIR}/wrangler.json" ]; then
  cat > "${APP_DIR}/wrangler.json" <<'JSON'
{
  "name": "gh-mirror-local",
  "main": "worker.js",
  "compatibility_date": "2026-01-01",
  "no_bundle": true
}
JSON
  echo ">>> 已生成 wrangler.json"
else
  echo ">>> wrangler.json 已存在，跳过生成"
fi

# 3. 定位 npx 绝对路径（systemd 的 PATH 极简，必须用绝对路径）
NPX_PATH="$(command -v npx || true)"
if [ -z "${NPX_PATH}" ]; then
  echo "[ERROR] 未找到 npx，请先安装 Node.js。" >&2
  exit 1
fi
echo ">>> npx 路径: ${NPX_PATH}"

# 4. 生成 systemd 单元
SERVICE_FILE="/etc/systemd/system/${SERVICE_NAME}.service"
echo ">>> 写入 ${SERVICE_FILE}（需要 sudo）"
sudo tee "${SERVICE_FILE}" > /dev/null <<EOF
[Unit]
Description=Gh-Mirror local workerd on port ${PORT}
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=${RUN_USER}
Group=${RUN_USER}
WorkingDirectory=${APP_DIR}
ExecStart=${NPX_PATH} workerd serve wrangler.json --socket-addr http=*:${PORT}
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

# 5. 启用并启动服务
echo ">>> 重新加载 systemd 并启动服务"
sudo systemctl daemon-reload
sudo systemctl enable --now "${SERVICE_NAME}"

# 6. 等待片刻并检查状态
sleep 2
echo ">>> 服务状态:"
sudo systemctl --no-pager --lines=0 status "${SERVICE_NAME}" || true

echo ""
echo ">>> 部署完成。验证命令:"
echo "    curl -sS http://localhost:${PORT}/healthz"
echo "    sudo journalctl -u ${SERVICE_NAME} -f"
