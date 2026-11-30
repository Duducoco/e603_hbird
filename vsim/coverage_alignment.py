"""Summarize which modules have complete point-by-point VCS coverage alignment."""
import argparse
import csv
from pathlib import Path

from coverage_vectors import xml


METRICS = {
    'line': ('line-pairs-vcs-layout', 'match', 'different', ('unmapped',)),
    'branch': ('branch-pairs-vcs-layout', 'match', 'different', ('unmapped', 'conflicting_exits')),
    'condition': ('condition-pairs-vcs-layout', 'match', 'different', ('unmapped',)),
    'toggle': ('toggle-pairs', 'same_hit', 'different_hit', ('ambiguous', 'vcs_only')),
    'fsm': ('fsm-pairs', 'same_hit', 'different_hit', ('ambiguous', 'vcs_only')),
}


def audit(vdb, reports, output):
    design = xml(vdb / 'snps/coverage/db/design/verilog.design.xml')
    modules = {definition.get('name') for definition in design.iter('srcdef')
               if definition.findall('srcinst')}
    results = {}
    for metric, (stem, same, different, unresolved) in METRICS.items():
        with (reports / f'{stem}-modules.csv').open(newline='') as stream:
            for row in csv.DictReader(stream):
                module = row['module']
                if not module:
                    module = '<unknown module>'
                modules.add(module)
                results[module, metric] = (int(row[same]), int(row[different]),
                                           sum(int(row[field]) for field in unresolved),
                                           int(row.get('verilator_only', 0)))

    temporary = output.with_suffix('.csv.tmp')
    complete, applicable = 0, 0
    with temporary.open('w', newline='') as stream:
        writer = csv.writer(stream)
        writer.writerow(('module', 'all_vcs_metrics_match', 'metric', 'match', 'different',
                         'unresolved_vcs_records', 'verilator_only_groups', 'status'))
        for module in sorted(modules):
            metric_rows = []
            has_vcs = False
            for metric in METRICS:
                same, different, unresolved, extra = results.get((module, metric), (0, 0, 0, 0))
                has_vcs |= bool(same or different or unresolved)
                if different or unresolved:
                    status = 'incomplete'
                elif same:
                    status = 'match'
                else:
                    status = 'no_vcs_points'
                metric_rows.append((metric, same, different, unresolved, extra, status))
            aligned = has_vcs and all(row[-1] != 'incomplete' for row in metric_rows)
            applicable += has_vcs
            complete += aligned
            for row in metric_rows:
                writer.writerow((module, int(aligned) if has_vcs else '', *row))
    temporary.replace(output)
    print(f'{complete}/{applicable} modules match all applicable VCS coverage metrics')
    return applicable > 0 and complete == applicable


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('vdb', type=Path)
    parser.add_argument('reports', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--require-match', action='store_true',
                        help='exit 1 unless all modules with VCS points match')
    args = parser.parse_args()
    aligned = audit(args.vdb, args.reports, args.output)
    if args.require_match and not aligned:
        raise SystemExit(1)
