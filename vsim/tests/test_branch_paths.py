import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from xml.etree import ElementTree

from coverage_pair_branch import nested_tree_exits, path_exits


class MixedBranchPaths(unittest.TestCase):
    def test_repeated_ternary_predicate_is_matched_by_parent_arm(self):
        spec = ElementTree.fromstring('''
            <branch_spec width="3" totalbranches="4">
                <branch_expr totalbranches="-2" id="2" index="1" parent_bit="0" file_id="1" exprstr="sel"/>
                <branch_expr totalbranches="-2" id="2" index="2" parent_bit="1" file_id="1" exprstr="repeated"/>
                <branch_expr totalbranches="-2" id="2" index="5" parent_bit="4" file_id="1" exprstr="repeated"/>
                <branch_vector id="0" vector="000011"/>
                <branch_vector id="1" vector="000101"/>
                <branch_vector id="2" vector="011000"/>
                <branch_vector id="3" vector="101000"/>
            </branch_spec>
        ''')
        with TemporaryDirectory() as directory:
            source = Path(directory) / 'repeated.sv'
            source.write_text('module test(input sel, repeated, a, b, c, d, output y);\n'
                              '  assign y = sel ? (repeated ? a : b)\n'
                              '                 : (repeated ? c : d);\n'
                              'endmodule\n')
            exits, _ = path_exits(spec, {'1': str(source)})
            self.assertEqual({(line, arm): paths for (_, line, arm, _), paths in exits.items()
                              if len(paths) == 1},
                             {(2, 'cond_then@32'): {0}, (2, 'cond_else@33'): {1},
                              (3, 'cond_then@32'): {2}, (3, 'cond_else@33'): {3}})

    def test_case_with_nested_ternaries_and_a_sibling_guard(self):
        spec = ElementTree.fromstring('''
            <branch_spec width="4">
                <branch_cexpr index="1" parent_bit="0">
                    <branch_citem index="1"/>
                    <branch_citem index="8"/>
                </branch_cexpr>
                <branch_expr totalbranches="-2" index="2" parent_bit="1"/>
                <branch_expr totalbranches="-2" index="3" parent_bit="2"/>
                <branch_expr totalbranches="-1" index="6" parent_bit="1"/>
            </branch_spec>
        ''')
        vectors = ['0--00111', '0--01011', '0--10001', '001----1', '010----1', '10000000']
        pairs = nested_tree_exits(spec, vectors)
        self.assertEqual([pairs[expr] for expr in spec.findall('branch_expr')],
                         [(2, 5), (3, 4), (6, 7)])
        self.assertEqual(nested_tree_exits(spec, vectors[:-1]), {})
        self.assertEqual(nested_tree_exits(spec, [*vectors[:-1], '100000-0']), {})
        self.assertEqual(nested_tree_exits(spec, [vectors[0], *vectors[:-1]]), {})

    def test_sequential_siblings_with_a_nested_true_arm(self):
        spec = ElementTree.fromstring('''
            <branch_spec width="4">
                <branch_expr totalbranches="-1" index="1" parent_bit="0"/>
                <branch_expr totalbranches="-1" index="3" parent_bit="2"/>
                <branch_expr totalbranches="-1" index="5" parent_bit="2"/>
                <branch_expr totalbranches="-1" index="6" parent_bit="5"/>
            </branch_spec>
        ''')
        vectors = ['00000001', '----0110', '----1010', '0011--10', '0101--10', '1000--10']
        pairs = nested_tree_exits(spec, vectors)
        self.assertEqual([pairs[expr] for expr in spec], [(1, 2), (3, 4), (5, 8), (6, 7)])
