# Journal to Financial Statements

A practice project: ~500 journal entries go through SQL Server views and end up as three financial statements in Excel.

```
CSV data  ->  SQL Server tables  ->  4 SQL views  ->  Excel  ->  IS, BS, CS
```

## Project structure

```
data/
  chart_of_accounts.csv
  journal_entries.csv
images/
  IS.png
  BS.png
  CS.png
Journal_to_Financial_Statements.sql
Journal_to_Financial_Statements.xlsx
README.md
```

## Data

- `chart_of_accounts.csv`: 24 accounts with type, statement and normal balance
- `journal_entries.csv`: one row per debit/credit line

## SQL script

Run top to bottom after loading the two CSVs as tables.

1. **Data checks**: unbalanced entries, missing accounts, name mismatches, invalid lines
2. **Tax accrual**: Dr 7000 Income Tax Expense / Cr 2200 Income Tax Payable at 22.5% (assumed rate, change `@Tax_Rate`). Safe to re-run
3. **`vw_general_ledger`**: running balance per account
4. **`vw_trial_balance`**: debit/credit balance per account
5. **`vw_income_statement`**: accounts grouped into Revenue, COGS, OpEx, Interest, Tax
6. **`vw_balance_sheet`**: accounts grouped into assets, liabilities, equity
7. **Verification**: ledger vs. direct totals, trial balance, net income, A = L + E

## Excel

`Journal_to_Financial_Statements.xlsx` pulls the 4 views from SQL Server and builds the 3 statements on top of them. The 4 view sheets are **hidden**; right-click a sheet tab and choose *Unhide* to see them.

### Income Statement
![Income Statement](images/IS.png)

### Balance Sheet
![Balance Sheet](images/BS.png)

### Cash Flow Statement
![Cash Flow Statement](images/CS.png)

## Design choices

- Balance signs come from `Normal_Balance` / `Account_Type`, so contra accounts (accumulated depreciation, dividends) need no special handling
- Trial balance reads the journal directly, not the ledger view, so the two cross-check each other
- No closing entries: net income appears on the balance sheet as *Current Year Earnings*

## Results

- Tax accrued: 68,604
- Net income after tax: 236,301
- Total assets: 1,088,565 (balances with liabilities + equity)

## Tools

SQL Server, Excel