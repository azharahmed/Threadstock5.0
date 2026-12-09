import os
import zipfile
import hashlib
import time

def build_zip():
    source_dir = 'review_packages/stock_counts/stage6_tier_b_revised'
    out_zip = 'stock_counts_stage6_tier_b_revised_package.zip'

    fixed_time = (2026, 10, 25, 20, 50, 0)

    with zipfile.ZipFile(out_zip, 'w', compression=zipfile.ZIP_DEFLATED) as zf:
        for root, dirs, files in os.walk(source_dir):
            dirs.sort()
            for file in sorted(files):
                full_path = os.path.join(root, file)
                rel_path = os.path.relpath(full_path, source_dir).replace('\\', '/')
                
                with open(full_path, 'rb') as f:
                    data = f.read()
                
                zinfo = zipfile.ZipInfo(rel_path, fixed_time)
                zinfo.external_attr = 0o644 << 16
                zf.writestr(zinfo, data)
                print(f"  Added: {rel_path} ({len(data)} bytes)")

    size = os.path.getsize(out_zip)
    h = hashlib.sha256(open(out_zip, 'rb').read()).hexdigest()
    print(f"\nCreated: {out_zip}")
    print(f"Size: {size} bytes")
    print(f"SHA-256: {h}")

if __name__ == '__main__':
    build_zip()
