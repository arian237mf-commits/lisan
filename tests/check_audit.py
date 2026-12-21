# Structural coverage only. Findings require manual review.
from pathlib import Path
s=Path('evidence/audit-01.md').read_text()
for key in ['Windows','Linux','Android','Web','iOS','macOS']:
 assert s.count('|'+key+'|')==1
for key in ['AXIOM','مجوزها','صوت بغدادی','قرآن','بازبین']:
 assert key in s
print('six hosts and five review points present')
