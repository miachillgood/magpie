"""Local server administration; no public moderation endpoint."""
import argparse
import sys
from app import connection, ID

parser = argparse.ArgumentParser()
parser.add_argument('id')
parser.add_argument('action', choices=['approve', 'hide'])
# A valid URL-safe collection ID can start with '-' or '--'.
argv = sys.argv[1:]
if argv and ID.fullmatch(argv[0]):
    argv.insert(0, '--')
args = parser.parse_args(argv)
if not ID.fullmatch(args.id):
    parser.error('Invalid collection ID')
with connection() as db:
    cursor = db.execute("UPDATE packs SET approved=? WHERE id=? AND visibility='public'", (int(args.action == 'approve'), args.id))
    if cursor.rowcount != 1:
        parser.error('Public submission not found')
print('Catalog status updated.')
