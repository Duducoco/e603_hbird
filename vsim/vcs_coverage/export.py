#!/usr/bin/env python3
"""Export a single VCS test subtree and its PreCov run receipt."""

import argparse
import csv
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

sys.dont_write_bytecode = True
from index import codec, require_output_path


def digest(path):
    return codec.executable_digest(path)


def export(args):
    run = args.run.resolve(strict=True)
    points = args.points if args.points is not None else run.parent.parent / 'points.xz'
    if not points.is_file():
        raise ValueError(f'Point table not found: {points}. Pass --points BUILD_DIR/points.xz')
    index = codec.load_index(points)
    if args.instance not in index['instances']:
        raise ValueError(f'Unknown VCS instance {args.instance!r}')
    elf = run / 'program.elf'
    elf_hash = digest(elf)
    if elf_hash != (run / 'elf.sha256').read_text().split()[0]:
        raise ValueError('Run ELF digest changed after preparation')
    input_hash = (run / 'input.sha256').read_text().split()[0]
    input_kind = (run / 'input.kind').read_text().strip()
    run_id_path = run / 'run.id'
    run_id = run_id_path.read_text().strip() if run_id_path.is_file() else run.name
    stimulus = args.stimulus
    if stimulus is None and input_kind == 'assembly':
        snapshots = [path for path in (run / 'program.S', run / 'program.s') if path.is_file()]
        if len(snapshots) == 1:
            stimulus = snapshots[0]
    if stimulus is None:
        raise ValueError('Pass --stimulus when the run has no unique archived assembly file')
    stimulus = stimulus.resolve(strict=True)
    stimulus_hash = digest(stimulus)
    if input_kind == 'assembly':
        if stimulus_hash != input_hash:
            raise ValueError('Stimulus does not match the assembly used in this VCS run')
        stimulus_provenance = 'compiled-by-runner'
    elif input_kind == 'elf':
        if elf_hash != input_hash or not args.attest_elf_stimulus:
            raise ValueError('For a prebuilt ELF, use --attest-elf-stimulus to supply its assembly provenance')
        stimulus_provenance = 'caller-attested-for-prebuilt-elf'
    else:
        raise ValueError(f'Unknown run input kind {input_kind!r}')
    asm_graph = args.asm_graph.resolve(strict=True)
    rtl_config = args.rtl_config.resolve(strict=True)
    if json.loads(rtl_config.read_text())['top_module'] != index['instances'][args.instance]:
        raise ValueError('RTL graph top module does not match the VCS instance')
    output = args.output.resolve()
    require_output_path(output)
    if output.exists():
        raise FileExistsError(f'Export already exists: {output}')
    output.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=output.parent, prefix='.e630-export-') as pending:
        staged = Path(pending) / 'export'
        staged.mkdir()
        vec = staged / 'coverage.csv'
        with vec.open('w') as stream:
            subprocess.run([sys.executable, str(Path(__file__).with_name('index.py')), 'query',
                            str(points), str(run / 'hits.bin'), '--instance', args.instance,
                            '--include-descendants'], stdout=stream, check=True)
        with vec.open(newline='') as stream:
            if next(csv.DictReader(stream), None) is None:
                raise ValueError('No native coverage points in the selected subtree')
        receipt = {
            'dut': 'e603', 'build_id': index['build_id'], 'run_id': run_id,
            'instance_path': args.instance, 'coverage_scope': 'subtree',
            'stimulus_id': args.stimulus_id or (stimulus.stem if args.stimulus else run_id),
            'stimulus': str(stimulus), 'stimulus_sha256': stimulus_hash,
            'stimulus_provenance': stimulus_provenance,
            'elf': str(elf), 'elf_sha256': elf_hash,
            'asm_graph': str(asm_graph), 'asm_graph_sha256': digest(asm_graph),
            'rtl_config_sha256': digest(rtl_config), 'coverage_csv': str(output / vec.name),
            'coverage_csv_sha256': digest(vec),
        }
        metadata = staged / 'run-receipt.json'
        metadata.write_text(json.dumps(receipt, indent=2) + '\n')
        staged.rename(output)
    print(output / metadata.name)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('run', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--points', type=Path, help='shared point table for a custom run directory')
    parser.add_argument('--instance', required=True)
    parser.add_argument('--stimulus', type=Path, help='assembly source (defaults to the archived program.S or program.s)')
    parser.add_argument('--stimulus-id')
    parser.add_argument('--attest-elf-stimulus', action='store_true',
                        help='attest that --stimulus produced the prebuilt ELF used in this run')
    parser.add_argument('--asm-graph', required=True, type=Path)
    parser.add_argument('--rtl-config', required=True, type=Path)
    args = parser.parse_args()
    try:
        export(args)
    except (KeyError, OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f'{parser.prog}: {error}\n')


if __name__ == '__main__':
    main()
