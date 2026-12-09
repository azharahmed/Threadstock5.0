import os
import hashlib
import zipfile

pkg_dir = os.path.abspath(r'review_packages/transfers/stage6/20261019_153000')
target_files = []

for root, dirs, files in os.walk(pkg_dir):
    for f in files:
        if f in ['SHA256SUMS.txt', 'stage6_offline_verification_review.zip', 'stage6_offline_verification_review.zip.sha256']:
            continue
        full_path = os.path.join(root, f)
        rel_path = os.path.relpath(full_path, pkg_dir).replace('\\', '/')
        target_files.append((rel_path, full_path))

target_files.sort(key=lambda x: x[0])
print(f'Total payload files: {len(target_files)}')

sums = []
for rel, full in target_files:
    with open(full, 'rb') as fp:
        h = hashlib.sha256(fp.read()).hexdigest()
    sums.append(f'{h}  {rel}')

sha_file = os.path.join(pkg_dir, 'SHA256SUMS.txt')
with open(sha_file, 'w', encoding='utf-8', newline='\n') as fp:
    fp.write('\n'.join(sums) + '\n')

print(f'Wrote {sha_file}')

zip_path = os.path.join(pkg_dir, 'stage6_offline_verification_review.zip')
if os.path.exists(zip_path):
    os.remove(zip_path)

with zipfile.ZipFile(zip_path, 'w', zipfile.ZIP_DEFLATED) as zf:
    zf.write(sha_file, 'SHA256SUMS.txt')
    for rel, full in target_files:
        zf.write(full, rel)

print(f'Created {zip_path}')

with open(zip_path, 'rb') as fp:
    zip_hash = hashlib.sha256(fp.read()).hexdigest()

zip_sha_file = os.path.join(pkg_dir, 'stage6_offline_verification_review.zip.sha256')
with open(zip_sha_file, 'w', encoding='utf-8', newline='\n') as fp:
    fp.write(f'{zip_hash}  stage6_offline_verification_review.zip\n')

print(f'ZIP SHA-256: {zip_hash}')
