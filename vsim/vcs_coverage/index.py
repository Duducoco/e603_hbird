#!/usr/bin/env python3
"""Run the workspace VCS bitmap tools with the E630 VDB adapter."""

import argparse
from collections import defaultdict
import csv
from functools import lru_cache
import hashlib
import importlib.util
import math
from pathlib import Path
import re
import sys


sys.dont_write_bytecode = True
DUT = Path(__file__).resolve().parents[2]
REFERENCE = DUT.parent / 'openc910/smart_run/vcs_coverage'
sys.path.insert(0, str(REFERENCE))
spec = importlib.util.spec_from_file_location('reference_vcs_index', REFERENCE / 'index.py')
codec = importlib.util.module_from_spec(spec)
spec.loader.exec_module(codec)
from vdb import METRICS, POINTS, Vdb, fsm_points, location, toggle_ranges, xml


def line_layout(shape):
    blocks = sorted(shape.iter('linebb'), key=lambda node: int(node.get('index')))
    indices = tuple(int(block.get('index')) for block in blocks)
    if indices != tuple(sorted(set(indices))) or (indices and indices[0] < 0):
        raise ValueError('Invalid VCS Line indices')
    points = [{'locations': [location(block, 'line_num')],
               'statements': [location(stmt, 'line_num') for stmt in block.iter('linestmt')
                              if stmt.get('line_ignore') == '0'],
               'signature': block.get('bbsig'), 'generate': block.get('generate_info'),
               'ignored': block.get('line_ignore') != '0'} for block in blocks]
    width = indices[-1] + 1 if indices else 0
    return points, width, None if len(indices) == width else tuple(slice(i, i + 1) for i in indices)


def toggle_layout(shape):
    points, kept = [], []
    width = 0
    for node in shape.find('tglshape'):
        if node.tag == 'node':
            bounds = ()
        elif node.tag == 'vectornode':
            bounds = (int(node.get('left')), int(node.get('right')))
        elif node.tag == 'arrays':
            bounds = tuple(map(int, (node.get('unpackedrange', '') + ' ' + node.get('packedrange', '')).split()))
        else:
            raise ValueError(f'Unsupported VCS Toggle shape {node.tag}')
        if len(bounds) % 2:
            raise ValueError('Invalid VCS Toggle bounds')
        stop = width + 2 * math.prod(map(len, toggle_ranges(bounds)))
        excluded = node.get('excluded')
        if excluded not in ('0', '1'):
            raise ValueError(f'Unexpected VCS Toggle exclusion flag {excluded!r}')
        if excluded == '0':
            points.append([location(node, 'line_num', 'file'), node.get('name'), bounds])
            if kept and kept[-1].stop == width:
                kept[-1] = slice(kept[-1].start, stop)
            else:
                kept.append(slice(width, stop))
        width = stop
    return points, width, None if kept == [slice(0, width)] else tuple(kept)


class E630Vdb(Vdb):
    @lru_cache(maxsize=1)
    def instances(self):
        return super().instances()

    def fingerprint(self):
        # Bind the point table to the projection rules as well as the VDB.
        return hashlib.sha256(('e630-vdb-v1:' + super().fingerprint()).encode()).hexdigest()

    @lru_cache(maxsize=None)
    def layouts(self, metric, test):
        native, shape_tag, binding_tag = METRICS[metric]
        modules, instances = self.instances()
        owners = dict(instances.values())
        shapes = list(self.shapes(native, 'shape').iter(shape_tag))
        rows = super().hits(test, metric)
        found = {}
        if metric == 'fsm':
            parameters = dict(line.split('\x01', 1) for line in
                              (self.database / 'auxiliary/verilog.instance_parameters.txt').read_text().splitlines())
            for shape in shapes:
                for binding in shape.findall(binding_tag):
                    name = binding.get('name')
                    points = list(fsm_points(shape, name, parameters))
                    checksum = shape.get('chksum')
                    if name in found or owners.get(name) != shape.get('name'):
                        raise ValueError(f'{test}: invalid FSM binding for {name}')
                    found[name] = (owners[name], checksum, points, len(points), None)
        else:
            bindings = {node.get('name'): node.get('chksum') for node in
                        self.shapes(native, 'info').iter('instance_data')}
            by_module = defaultdict(list)
            for shape in shapes:
                module = (shape.get('name').partition(' ( parameter ')[0].rstrip() if metric == 'toggle'
                          else modules[shape.get('id')])
                checksum = shape.get('chksum')
                if metric == 'line':
                    layout = line_layout(shape)
                elif metric == 'toggle':
                    layout = toggle_layout(shape)
                else:
                    points = list(POINTS[metric](shape))
                    layout = points, len(points), None
                    for binding in shape.findall(binding_tag):
                        name, owner = instances[binding.get('id')]
                        if owner != module or bindings.setdefault(name, checksum) != checksum:
                            raise ValueError(f'{test}: conflicting {metric} binding for {name}')
                by_module[module].append((checksum, *layout))
            if missing := bindings.keys() - rows.keys():
                raise ValueError(f'{test}: missing {metric} vector for {min(missing)}')
            for name, (bits, actual_checksum) in rows.items():
                module = owners[name]
                checksum = bindings.get(name, actual_checksum)
                matches = [item for item in by_module[module]
                           if item[2] == len(bits) and (checksum is None or checksum == item[0])]
                # A checksum-less row must resolve to one descriptor sequence.
                if not matches or any(item[1:] != matches[0][1:] for item in matches):
                    raise ValueError(f'{test}: ambiguous or unknown {metric} layout for {name}')
                chosen = min(matches, key=lambda item: item[0])
                found[name] = (module, *chosen)
        if found.keys() != rows.keys():
            raise ValueError(f'{test}: static and runtime {metric} bindings differ')
        for name, (_, checksum, _, width, _) in found.items():
            bits, actual = rows[name]
            if len(bits) != width or (actual is not None and actual != checksum):
                raise ValueError(f'{test}: {metric} vector does not match layout at {name}')
        return found, rows

    def hits(self, test, metric):
        found, rows = self.layouts(metric, test)
        return {name: (bits if found[name][4] is None else ''.join(bits[part] for part in found[name][4]),
                       found[name][1]) for name, (bits, _) in rows.items()}


def build_index(args):
    vdb = E630Vdb(args.vdb)
    layout_id = vdb.fingerprint()
    executable = codec.executable_digest(args.simv)
    build_id = hashlib.sha256(codec.json_bytes([codec.VERSION, layout_id, executable])).hexdigest()
    if args.points.exists():
        raise ValueError(f'Point table already exists: {args.points}')
    shapes = []
    shape_ids = {}
    signatures = {}
    groups = []
    raw_slots = {}
    offset = 0
    for metric in sorted(METRICS):
        layouts, _ = vdb.layouts(metric, args.test)
        for name, (module, checksum, points, width, projection) in sorted(layouts.items()):
            if id(points) not in signatures:
                signatures[id(points)] = hashlib.sha256(codec.json_bytes(points)).hexdigest()
            signature = signatures[id(points)]
            key = metric, module, signature
            if key not in shape_ids:
                shape_ids[key] = len(shapes)
                shapes.append(points)
            kept = width if projection is None else sum(part.stop - part.start for part in projection)
            groups.append([metric, module, name, shape_ids[key], checksum, kept, offset])
            if projection is not None:
                raw_slots[str(len(groups) - 1)] = [width, [[part.start, part.stop] for part in projection]]
            offset += kept
    index = {'version': codec.VERSION, 'build_id': build_id, 'layout_id': layout_id,
             'bit_count': offset, 'groups': groups, 'raw_slots': raw_slots,
             'instances': dict(vdb.instances()[1].values())}
    codec.write_compressed(args.points, codec.json_bytes(index), b'\n',
                           codec.json_bytes({'source': vdb.source_files(), 'shapes': shapes}))
    print(f'{offset:,} points in {len(shapes):,} shapes and {len(groups):,} metric/instance groups')


def capture(args):
    vdb = E630Vdb(args.vdb)
    index, layout_id = codec.capture_index(args.points, vdb, args.cache)
    if layout_id != index['layout_id'] or 'raw_slots' not in index:
        raise ValueError('VDB layout does not match the E630 point table')
    raw = {metric: Vdb.hits(vdb, args.test, metric) for metric in METRICS}
    values = []
    for group_id, (metric, _, name, _, checksum, width, _) in enumerate(index['groups']):
        row = raw[metric].pop(name, None)
        if row is None:
            raise ValueError(f'{args.test}: missing {metric} vector for {name}')
        bits, actual = row
        slots = index['raw_slots'].get(str(group_id))
        expected = width if slots is None else slots[0]
        if len(bits) != expected or (actual is not None and actual != checksum):
            raise ValueError(f'{args.test}: {metric} vector does not match layout at {name}')
        values.append(bits if slots is None else ''.join(bits[first:last] for first, last in slots[1]))
    if any(raw.values()):
        raise ValueError(f'{args.test}: unexpected VCS vectors for {next(m for m in raw if raw[m])}')
    bits = ''.join(values)
    if len(bits) != index['bit_count']:
        raise ValueError('Projected bitmap width differs from the point table')
    codec.write_bitmap(args.output, index, int(bits or '0', 2))
    print(f'{len(bits):,} points, {bits.count("1"):,} hits in {args.output}')


def subtree_summary(args):
    index = codec.load_index(args.points)
    instances = index['instances']
    if args.instance not in instances:
        raise ValueError(f'Unknown instance {args.instance!r}')
    bitmap = codec.bitmap_string(codec.load_bitmap(args.hits, index), index)
    counts = {metric: [0, 0] for metric in METRICS}
    for metric, _, instance, _, _, width, offset in index['groups']:
        if instance == args.instance or instance.startswith(args.instance + '.'):
            counts[metric][0] += bitmap.count('1', offset, offset + width)
            counts[metric][1] += width
    writer = csv.writer(sys.stdout)
    writer.writerow(('instance', 'module', 'metric', 'hits', 'points', 'pct'))
    for metric, (hits, total) in counts.items():
        writer.writerow((args.instance, instances[args.instance], metric, hits, total,
                         f'{100 * hits / total:.2f}' if total else ''))


def require_output_path(path):
    target = path.resolve()
    run_root = DUT / 'vsim/run'
    if target.is_relative_to(DUT) and (target == run_root or not target.is_relative_to(run_root)):
        raise ValueError(f'Output must be under vsim/run or outside the E630 checkout: {path}')


def main():
    codec.Vdb = E630Vdb
    command = sys.argv[1] if len(sys.argv) > 1 else ''
    if command in ('', '-h', '--help'):
        print('Usage: index.py {index,capture,verify,merge,query,vectors,summary,subtree-summary} ...\n'
              'Use index.py COMMAND --help for command options.')
        return
    if command == 'merge':
        reference_merge = codec.merge

        def merge(args):
            require_output_path(args.output)
            reference_merge(args)

        codec.merge = merge
    if command in ('index', 'capture', 'subtree-summary'):
        parser = argparse.ArgumentParser(prog=f'index.py {command}')
        if command == 'index':
            parser.add_argument('vdb', type=Path)
            parser.add_argument('points', type=Path)
            parser.add_argument('--simv', required=True, type=Path)
            parser.add_argument('--test', required=True)
        elif command == 'capture':
            parser.add_argument('points', type=Path)
            parser.add_argument('vdb', type=Path)
            parser.add_argument('test')
            parser.add_argument('output', type=Path)
            parser.add_argument('--cache', type=Path, help='reuse validated point-table data for unchanged inputs')
        else:
            parser.add_argument('points', type=Path)
            parser.add_argument('hits', type=Path)
            parser.add_argument('--instance', required=True)
        args = parser.parse_args(sys.argv[2:])
        try:
            if command == 'subtree-summary':
                subtree_summary(args)
            else:
                if not re.fullmatch(r'[a-zA-Z0-9_][a-zA-Z0-9_.-]*', args.test):
                    parser.error('invalid VCS test name')
                require_output_path(args.points if command == 'index' else args.output)
                (build_index if command == 'index' else capture)(args)
        except (KeyError, ValueError, OSError) as error:
            parser.exit(1, f'{parser.prog}: {error}\n')
    else:
        codec.main()


if __name__ == '__main__':
    main()
