module.exports = {
  apps: [
    {
      name: "gomez-apk-webhook",
      script: "/home/ubuntu/Gomez-/scripts/local_ci/webhook_server.py",
      interpreter: "/usr/bin/python3",
      cwd: "/home/ubuntu/Gomez-",
      instances: 1,
      exec_mode: "fork",
      autorestart: true,
      watch: false,
      max_memory_restart: "64M",
      time: true,
      out_file: "/home/ubuntu/.local/state/gomez-apk-webhook/listener.log",
      error_file: "/home/ubuntu/.local/state/gomez-apk-webhook/listener-error.log",
      env: {
        PYTHONUNBUFFERED: "1",
        PYTHONDONTWRITEBYTECODE: "1",
      },
    },
  ],
};
