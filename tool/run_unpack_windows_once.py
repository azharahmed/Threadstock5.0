import subprocess
import time
import sys
import os

cmd = [
    r'C:\flutter\bin\flutter.bat',
    'assemble',
    '-dTargetPlatform=windows-x64',
    '-dBuildMode=release',
    'unpack_windows'
]

log_path = r'D:\Threadstock5.0\unpack_windows_regeneration.log'
start_ts = time.strftime('%Y-%m-%d %H:%M:%S %z')
start_time = time.time()
print(f'Starting unpack_windows regeneration at {start_ts}...')

with open(log_path, 'w', encoding='utf-8') as log_file:
    log_file.write('# ThreadStock 5.0 unpack_windows Regeneration Log\n')
    log_file.write(f'# Command: {" ".join(cmd)}\n')
    log_file.write(f'# Working Directory: D:\\Threadstock5.0\n')
    log_file.write(f'# Started: {start_ts}\n\n')
    log_file.flush()
    
    proc = subprocess.Popen(
        cmd,
        cwd=r'D:\Threadstock5.0',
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

print(f'\nProcess finished with exit code {exit_code} in {duration:.2f} seconds.')
sys.exit(exit_code)
