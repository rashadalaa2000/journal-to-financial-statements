-- GL Practice Project
-- Sources: dbo.chart_of_accounts, dbo.journal_entries
-- Order: 1 checks -> 2 tax entry -> 3-6 views -> 7 verification


-- 1. DATA CHECKS (all should return 0 rows, except 1.2 where totals must match)

-- 1.1 unbalanced entries
SELECT Entry_No, SUM(Debit) AS Dr, SUM(Credit) AS Cr
FROM dbo.journal_entries
GROUP BY Entry_No
HAVING SUM(Debit) <> SUM(Credit);

-- 1.2 total debit = total credit
SELECT SUM(Debit) AS Total_Dr, SUM(Credit) AS Total_Cr
FROM dbo.journal_entries;

-- 1.3 account codes missing from chart
SELECT DISTINCT j.Account_Code
FROM dbo.journal_entries j
LEFT JOIN dbo.chart_of_accounts c ON c.Account_Code = j.Account_Code
WHERE c.Account_Code IS NULL;

-- 1.4 account name mismatch
SELECT DISTINCT j.Account_Code, j.Account_Name, c.Account_Name AS Chart_Name
FROM dbo.journal_entries j
JOIN dbo.chart_of_accounts c ON c.Account_Code = j.Account_Code
WHERE j.Account_Name <> c.Account_Name;

-- 1.5 lines with both sides or neither side
SELECT *
FROM dbo.journal_entries
WHERE (Debit > 0 AND Credit > 0)
   OR (ISNULL(Debit, 0) = 0 AND ISNULL(Credit, 0) = 0);

-- 1.6 entry number with more than one date
SELECT Entry_No
FROM dbo.journal_entries
GROUP BY Entry_No
HAVING COUNT(DISTINCT [Date]) > 1;
GO


-- 2. INCOME TAX ENTRY (Dr 7000 / Cr 2200), re-run safe
-- to change the rate: DELETE FROM dbo.journal_entries WHERE Entry_No = N'ADJ-TAX-001';
DECLARE @Tax_Rate          DECIMAL(5,4) = 0.2250;   -- assumed rate
DECLARE @Period_End        DATE = (SELECT MAX([Date]) FROM dbo.journal_entries);
DECLARE @Income_Before_Tax INT;
DECLARE @Tax_Amount        INT;

IF EXISTS (SELECT 1 FROM dbo.journal_entries WHERE Entry_No = N'ADJ-TAX-001')
    PRINT 'Tax entry already exists - skipped.';
ELSE
BEGIN
    SELECT @Income_Before_Tax = SUM(ISNULL(j.Credit, 0) - ISNULL(j.Debit, 0))
    FROM dbo.journal_entries j
    JOIN dbo.chart_of_accounts c ON c.Account_Code = j.Account_Code
    WHERE c.Statement = N'Income Statement';

    SET @Tax_Amount = CASE WHEN @Income_Before_Tax > 0
                           THEN CAST(ROUND(@Income_Before_Tax * @Tax_Rate, 0) AS INT)
                           ELSE 0 END;

    IF @Tax_Amount > 0
        INSERT INTO dbo.journal_entries
            (Entry_No, [Date], Entry_Type, Reference, Party, Description,
             Account_Code, Account_Name, Debit, Credit)
        VALUES
            (N'ADJ-TAX-001', @Period_End, N'Adjusting', N'TAX-ACCRUAL', N'Tax Authority',
             N'Income tax expense for the period', 7000, N'Income Tax Expense', @Tax_Amount, 0),
            (N'ADJ-TAX-001', @Period_End, N'Adjusting', N'TAX-ACCRUAL', N'Tax Authority',
             N'Income tax payable for the period', 2200, N'Income Tax Payable', 0, @Tax_Amount);

    PRINT CONCAT('Income before tax = ', @Income_Before_Tax, ' | Tax = ', @Tax_Amount);
END
GO


-- 3. GENERAL LEDGER
CREATE OR ALTER VIEW dbo.vw_general_ledger AS
SELECT
    c.Account_Code,
    c.Account_Name,
    c.Account_Type,
    j.[Date],
    j.Entry_No,
    j.Description,
    j.Debit,
    j.Credit,
    SUM(CASE WHEN c.Normal_Balance = 'Debit'
             THEN ISNULL(j.Debit, 0) - ISNULL(j.Credit, 0)
             ELSE ISNULL(j.Credit, 0) - ISNULL(j.Debit, 0) END)
        OVER (PARTITION BY c.Account_Code
              ORDER BY j.[Date], j.Entry_No
              ROWS UNBOUNDED PRECEDING) AS Running_Balance
FROM dbo.journal_entries j
JOIN dbo.chart_of_accounts c ON c.Account_Code = j.Account_Code;
GO


-- 4. TRIAL BALANCE
CREATE OR ALTER VIEW dbo.vw_trial_balance AS
WITH totals AS (
    SELECT
        c.Account_Code, c.Account_Name, c.Account_Type, c.Statement,
        SUM(ISNULL(j.Debit, 0))  AS Total_Debit,
        SUM(ISNULL(j.Credit, 0)) AS Total_Credit
    FROM dbo.journal_entries j
    JOIN dbo.chart_of_accounts c ON c.Account_Code = j.Account_Code
    GROUP BY c.Account_Code, c.Account_Name, c.Account_Type, c.Statement
)
SELECT
    Account_Code, Account_Name, Account_Type, Statement,
    Total_Debit, Total_Credit,
    CASE WHEN Total_Debit  > Total_Credit THEN Total_Debit  - Total_Credit ELSE 0 END AS Debit_Balance,
    CASE WHEN Total_Credit > Total_Debit  THEN Total_Credit - Total_Debit  ELSE 0 END AS Credit_Balance
FROM totals;
GO


-- 5. INCOME STATEMENT
-- sections: 1 Revenue, 2 COGS, 3 OpEx, 4 Interest, 5 Tax
CREATE OR ALTER VIEW dbo.vw_income_statement AS
WITH x AS (
    SELECT
        Account_Code,
        Account_Name,
        CASE
            WHEN Account_Code IN (4000, 4100)       THEN 1
            WHEN Account_Code = 5000                THEN 2
            WHEN Account_Code = 6500                THEN 4
            WHEN Account_Code = 7000                THEN 5
            WHEN Account_Code BETWEEN 6000 AND 6999 THEN 3
        END AS Section_Order,
        CASE WHEN Account_Type = 'Revenue'
             THEN Credit_Balance - Debit_Balance
             ELSE Debit_Balance - Credit_Balance
        END AS Amount
    FROM dbo.vw_trial_balance
    WHERE Statement = 'Income Statement'
)
SELECT
    Account_Code,
    Account_Name,
    CHOOSE(Section_Order, 'Revenue', 'Cost of Goods Sold', 'Operating Expenses',
                          'Interest Expense', 'Income Tax') AS IS_Section,
    Section_Order,
    Amount
FROM x;
GO


-- 6. BALANCE SHEET
-- sections: 1 Current Assets, 2 Non-Current Assets, 3 Current Liab,
--           4 Non-Current Liab, 5 Equity (incl. Current Year Earnings)
CREATE OR ALTER VIEW dbo.vw_balance_sheet AS
WITH bs AS (
    SELECT
        Account_Code,
        Account_Name,
        CASE
            WHEN Account_Code < 1500 THEN 1
            WHEN Account_Code < 2000 THEN 2
            WHEN Account_Code < 2500 THEN 3
            WHEN Account_Code < 3000 THEN 4
            ELSE 5
        END AS Section_Order,
        CASE WHEN Account_Type = 'Asset'
             THEN Debit_Balance - Credit_Balance
             ELSE Credit_Balance - Debit_Balance
        END AS Amount
    FROM dbo.vw_trial_balance
    WHERE Statement = 'Balance Sheet'

    UNION ALL

    SELECT NULL, 'Current Year Earnings', 5,
           SUM(CASE WHEN Section_Order = 1 THEN Amount ELSE -Amount END)
    FROM dbo.vw_income_statement
)
SELECT
    Account_Code,
    Account_Name,
    CHOOSE(Section_Order, 'Current Assets', 'Non-Current Assets',
           'Current Liabilities', 'Non-Current Liabilities', 'Equity') AS BS_Section,
    Section_Order,
    Amount
FROM bs;
GO


-- 7. VERIFICATION

-- 7.1 GL last running balance = direct total (0 rows)
WITH last_row AS (
    SELECT Account_Code, Running_Balance,
           ROW_NUMBER() OVER (PARTITION BY Account_Code
                              ORDER BY [Date] DESC, Entry_No DESC) AS rn
    FROM dbo.vw_general_ledger
),
direct AS (
    SELECT j.Account_Code,
           SUM(CASE WHEN c.Normal_Balance = 'Debit'
                    THEN ISNULL(j.Debit, 0) - ISNULL(j.Credit, 0)
                    ELSE ISNULL(j.Credit, 0) - ISNULL(j.Debit, 0) END) AS Expected
    FROM dbo.journal_entries j
    JOIN dbo.chart_of_accounts c ON c.Account_Code = j.Account_Code
    GROUP BY j.Account_Code
)
SELECT d.Account_Code, d.Expected, l.Running_Balance
FROM direct d
JOIN last_row l ON l.Account_Code = d.Account_Code AND l.rn = 1
WHERE d.Expected <> l.Running_Balance;

-- 7.2 trial balance sides equal, and match the journal
SELECT SUM(Debit_Balance)  AS TB_Dr_Balance,
       SUM(Credit_Balance) AS TB_Cr_Balance,
       SUM(Total_Debit)    AS TB_Total_Dr,
       SUM(Total_Credit)   AS TB_Total_Cr
FROM dbo.vw_trial_balance;

SELECT SUM(Debit) AS Journal_Dr, SUM(Credit) AS Journal_Cr
FROM dbo.journal_entries;

-- 7.3 unclassified income statement rows (0 rows)
SELECT * FROM dbo.vw_income_statement WHERE IS_Section IS NULL;

-- 7.4 net income: view vs direct (must match)
SELECT SUM(CASE WHEN Section_Order = 1 THEN Amount ELSE -Amount END) AS Net_Income_View
FROM dbo.vw_income_statement;

SELECT SUM(ISNULL(j.Credit, 0) - ISNULL(j.Debit, 0)) AS Net_Income_Direct
FROM dbo.journal_entries j
JOIN dbo.chart_of_accounts c ON c.Account_Code = j.Account_Code
WHERE c.Statement = 'Income Statement';

-- 7.5 income statement by section
SELECT IS_Section, Section_Order, SUM(Amount) AS Total
FROM dbo.vw_income_statement
GROUP BY IS_Section, Section_Order
ORDER BY Section_Order;

-- 7.6 assets = liabilities + equity
SELECT
    SUM(CASE WHEN Section_Order <= 2 THEN Amount END) AS Total_Assets,
    SUM(CASE WHEN Section_Order >= 3 THEN Amount END) AS Total_Liab_and_Equity
FROM dbo.vw_balance_sheet;

-- 7.7 unclassified balance sheet rows (0 rows)
SELECT * FROM dbo.vw_balance_sheet WHERE BS_Section IS NULL;
