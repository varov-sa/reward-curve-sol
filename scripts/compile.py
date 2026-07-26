#!/usr/bin/env python3
'''Compile the standalone reward curve contract with solc.'''
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'RewardCurve.sol'
OUTPUT = ROOT / 'build'

def main() -> int:
    OUTPUT.mkdir(exist_ok=True)
    command = ['solc', '--bin', '--abi', '--overwrite', '-o', str(OUTPUT), str(SOURCE)]
    try:
        subprocess.run(command, check=True)
    except FileNotFoundError:
        print('solc is required', file=sys.stderr)
        return 127
    except subprocess.CalledProcessError as exc:
        return exc.returncode
    return 0

if __name__ == '__main__':
    raise SystemExit(main())
