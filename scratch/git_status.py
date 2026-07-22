import subprocess
import os

try:
    res = subprocess.run(["git", "status"], capture_output=True, text=True, check=True)
    out = res.stdout + "\n" + res.stderr
except Exception as e:
    out = str(e)

with open("scratch/git_status.txt", "w", encoding="utf-8") as f:
    f.write(out)
