import unittest
from tools.tutor_compare import compare


class PairedRuns(unittest.TestCase):
    def test_unrated_cost_and_outcome_are_not_zero(self):
        rows = [dict(case='X',role='friend',register='baghdad',input=2,output=3,cost=1,ms=17,
                     abstention=True,accuracy=None,citation=None,register_fit=None,transfer=None)]
        other = [{**rows[0],'cost':None,'register_fit':True,'review':'fixture'}]
        report = compare(rows,other)
        self.assertEqual(report['cost']['paired'],0)
        self.assertIsNone(report['cost']['delta'])
        self.assertIsNone(report['register_fit']['delta'])
        self.assertEqual(report['abstention']['paired'],1)
        self.assertEqual(report['input']['delta'],0)

    def test_matched_ids_and_independent_evidence_required(self):
        row = dict(case='A',role='teacher',register='shared',input=3,output=1,cost=0,ms=17,
                   abstention=False,accuracy=True,citation=True,register_fit=None,transfer=False,review='fixture only')
        report=compare([row],[{**row,'transfer':True,'input':1}])
        self.assertEqual(report['transfer']['delta'],1)
        self.assertEqual(report['input']['delta'],-2)
        for other in [[],[row,row],[{**row,'case':'B'}],[{**row,'role':'examiner'}],
                      [{**row,'review':None}],[{**row,'input':-1}],[{**row,'accuracy':2}]]:
            with self.assertRaises(ValueError):
                compare([row],other)
