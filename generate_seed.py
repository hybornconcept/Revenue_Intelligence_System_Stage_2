import random
import uuid
from datetime import datetime, timedelta

def random_date(start, end):
    delta = end - start
    int_delta = (delta.days * 24 * 60 * 60) + delta.seconds
    random_second = random.randrange(int_delta)
    return start + timedelta(seconds=random_second)

reps = [
    (str(uuid.uuid4()), f'Rep {i}', f'rep{i}@riscrm.io', random.choice(['West', 'East', 'North', 'South']), random.randint(3, 6)*100000)
    for i in range(1, 9)
]

accounts = [
    (str(uuid.uuid4()), f'Account {i}', random.choice(['Tech', 'Finance', 'Telecom']), random.choice(['enterprise', 'mid_market', 'smb', 'startup']), f'CRM-A{i:03d}')
    for i in range(1, 151)
]

contacts = [
    (str(uuid.uuid4()), random.choice(accounts)[0], f'First{i}', f'Last{i}', f'c{i}@domain.com')
    for i in range(1, 301)
]

deals = []
start_date = datetime(2024, 1, 1)
end_date = datetime(2025, 2, 28)

for i in range(1, 401):    # Generating exactly 400 deals
    account = random.choice(accounts)
    rep = random.choice(reps)
    amount = random.randint(10, 500) * 1000
    expected_close = random_date(start_date, datetime(2025, 12, 31))
    
    stage = random.choices(
        ['prospect', 'qualified', 'demo', 'proposal', 'negotiation', 'closed_won', 'closed_lost'],
        weights=[10, 10, 15, 15, 10, 25, 15]
    )[0]
    
    # Calculate probabilities correctly and limit expected close where needed
    prob = 0
    if stage == 'closed_won': prob = 100
    elif stage == 'closed_lost': prob = 0
    elif stage == 'negotiation': prob = 70
    elif stage == 'proposal': prob = 50
    elif stage == 'demo': prob = 30
    elif stage == 'qualified': prob = 20
    else: prob = 10
    
    deals.append((str(uuid.uuid4()), account[0], rep[0], f'Deal {i}', stage, amount, prob, expected_close.strftime('%Y-%m-%d'), f'D{i:03d}'))

subs = [
    (str(uuid.uuid4()), a[0], random.choice(['Starter', 'Pro', 'Enterprise']), random.randint(5, 50)*100, random.choice(['active', 'churned', 'at_risk', 'expanded', 'new']))
    for a in accounts
]

with open('sql/seed_data.sql', 'w') as f:
    f.write("-- REVENUE INTELLIGENCE SYSTEM (RIS) SEED DATA (Generated)\n")
    
    # Reps
    f.write("INSERT INTO sales_reps (id, name, email, region, quota_usd) VALUES\n")
    lines = []
    for r in reps:
        lines.append(f"  ('{r[0]}', '{r[1]}', '{r[2]}', '{r[3]}', {r[4]})")
    f.write(",\n".join(lines) + ";\n\n")

    # Accounts
    f.write("INSERT INTO accounts (id, name, industry, tier, crm_account_id) VALUES\n")
    lines = []
    for a in accounts:
        lines.append(f"  ('{a[0]}', '{a[1]}', '{a[2]}', '{a[3]}', '{a[4]}')")
    f.write(",\n".join(lines) + ";\n\n")

    # Deals
    f.write("INSERT INTO deals (id, account_id, owner_id, name, stage, amount_usd, probability, expected_close, crm_deal_id) VALUES\n")
    lines = []
    for d in deals:
        lines.append(f"  ('{d[0]}', '{d[1]}', '{d[2]}', '{d[3]}', '{d[4]}', {d[5]}, {d[6]}, '{d[7]}', '{d[8]}')")
    f.write(",\n".join(lines) + ";\n\n")

    # Subscriptions
    f.write("INSERT INTO subscriptions (id, account_id, plan_name, mrr_usd, status, start_date) VALUES\n")
    lines = []
    for s in subs:
        lines.append(f"  ('{s[0]}', '{s[1]}', '{s[2]}', {s[3]}, '{s[4]}', '2024-01-01')")
    f.write(",\n".join(lines) + ";\n\n")

print("Generated sql/seed_data.sql successfully!")
