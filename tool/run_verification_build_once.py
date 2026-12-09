import subprocess
import time
import sys
import os

flutter_bin = r'C:\flutter\bin\flutter.bat' if os.path.exists(r'C:\flutter\bin\flutter.bat') else 'flutter'

cmd = [
    flutter_bin, 'build', 'windows', '--release',
    '--dart-define=THREADSTOCK_VERIFICATION_MODE=true',
    '--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true'
]

log_path = r'd:\Threadstock5.0\build_stage6_run.log'
start_ts = time.strftime('%Y-%m-%d %H:%M:%S %z')
start_time = time.time()
print(f'Starting verification build at {start_ts}...')

with open(log_path, 'w', encoding='utf-8') as log_file:
    log_file.write('# ThreadStock 5.0 Verification Build Log\n')
    log_file.write(f'# Command: {" ".join(cmd)}\n')
    log_file.write(f'# Started: {start_ts}\n\n')
    log_file.flush()
    
    proc = subprocess.Popen(
        cmd,
        cwd=r'd:\Threadstock5.0',
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        encoding='utf-8',
        errors='replace'
    )
    
    for line in proc.stdout:
        sys.stdout.write(line)
        sys.stdout.flush()
        log_file.write(line)
        log_file.flush()
        
    proc.wait()
    duration = time.time() - start_time
    exit_code = proc.returncode
    end_ts = time.strftime('%Y-%m-%d %H:%M:%S %z')
    log_file.write(f'\n# Exit Code: {exit_code}\n')
    log_file.write(f'# Duration: {duration:.2f} seconds\n')
    log_file.write(f'# Finished: {end_ts}\n')

print(f'\nBuild finished with exit code {exit_code} in {duration:.2f} seconds.')
sys.exit(exit_code)
