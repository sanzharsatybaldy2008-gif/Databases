-- 3.1 Setup: Create Test Database
CREATE TABLE accounts (
    id SERIAL PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    balance DECIMAL(10, 2) DEFAULT 0.00
);

CREATE TABLE products (
    id SERIAL PRIMARY KEY,
    shop VARCHAR(100) NOT NULL,
    product VARCHAR(100) NOT NULL,
    price DECIMAL(10, 2) NOT NULL
);

INSERT INTO accounts (name, balance) VALUES
('Alice', 1000.00),
('Bob', 500.00),
('Wally', 750.00);

INSERT INTO products (shop, product, price) VALUES
('Joe''s Shop', 'Coke', 2.50),
('Joe''s Shop', 'Pepsi', 3.00);

-- 3.2 Task 1: Basic Transaction with COMMIT
BEGIN;
UPDATE accounts SET balance = balance - 100.00 WHERE name = 'Alice';
UPDATE accounts SET balance = balance + 100.00 WHERE name = 'Bob';
COMMIT;
-- a) After the transaction, Alice's balance is 900.00 and Bob's balance is 600.00.
-- b) It is important because both updates are one money transfer. They must both succeed or both fail so money does not disappear or appear out of nowhere.
-- c) If the system crashed between the two updates without a transaction, Alice would lose 100.00, and Bob would not receive it. The database would have wrong data.

-- 3.3 Task 2: Using ROLLBACK
BEGIN;
UPDATE accounts SET balance = balance - 500.00 WHERE name = 'Alice';
SELECT * FROM accounts WHERE name = 'Alice';
-- Oops! Wrong amount, let's undo
ROLLBACK;
SELECT * FROM accounts WHERE name = 'Alice';
-- a) After the UPDATE and before ROLLBACK, Alice's balance was 400.00.
-- b) After ROLLBACK, Alice's balance returned to 900.00.
-- c) We use ROLLBACK when a user enters wrong data, when there is an error during payment, or when a program crashes before finishing all steps.

-- 3.4 Task 3: Working with SAVEPOINTS
BEGIN;
UPDATE accounts SET balance = balance - 100.00 WHERE name = 'Alice';
SAVEPOINT my_savepoint;
UPDATE accounts SET balance = balance + 100.00 WHERE name = 'Bob';
-- Oops, should transfer to Wally instead
ROLLBACK TO my_savepoint;
UPDATE accounts SET balance = balance + 100.00 WHERE name = 'Wally';
COMMIT;
-- a) After COMMIT, Alice's balance is 800.00, Bob's balance is 600.00, and Wally's balance is 850.00.
-- b) Bob's account was credited temporarily during the transaction, but ROLLBACK TO my_savepoint cancelled that update. So in the final state, Bob's balance did not change.
-- c) SAVEPOINT allows us to undo only one wrong step instead of cancelling the whole transaction and doing the first correct steps again.

-- 3.5 Task 4: Isolation Level Demonstration
-- Scenario A: READ COMMITTED
-- Terminal 1:
BEGIN TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- Wait for Terminal 2 to make changes and COMMIT
SELECT * FROM products WHERE shop = 'Joe''s Shop';
COMMIT;

-- Terminal 2:
BEGIN;
DELETE FROM products WHERE shop = 'Joe''s Shop';
INSERT INTO products (shop, product, price) VALUES ('Joe''s Shop', 'Fanta', 3.50);
COMMIT;

-- Scenario B: SERIALIZABLE
-- Terminal 1:
BEGIN TRANSACTION ISOLATION LEVEL SERIALIZABLE;
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- Wait for Terminal 2 to make changes and COMMIT
SELECT * FROM products WHERE shop = 'Joe''s Shop';
COMMIT;

-- Terminal 2:
BEGIN;
DELETE FROM products WHERE shop = 'Joe''s Shop';
INSERT INTO products (shop, product, price) VALUES ('Joe''s Shop', 'Fanta', 3.50);
COMMIT;
-- a) In Scenario A, before Terminal 2 commits, Terminal 1 sees Coke (2.50) and Pepsi (3.00). After Terminal 2 commits, Terminal 1 sees Fanta (3.50).
-- b) In Scenario B, Terminal 1 sees Coke (2.50) and Pepsi (3.00) both before and after Terminal 2 commits.
-- c) READ COMMITTED shows new data as soon as another transaction commits it. SERIALIZABLE keeps a fixed snapshot of the database from the start of the transaction, so other committed changes do not affect it until the transaction finishes.

-- 3.6 Task 5: Phantom Read Demonstration
-- Terminal 1:
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
SELECT MAX(price), MIN(price) FROM products WHERE shop = 'Joe''s Shop';
-- Wait for Terminal 2
SELECT MAX(price), MIN(price) FROM products WHERE shop = 'Joe''s Shop';
COMMIT;

-- Terminal 2:
BEGIN;
INSERT INTO products (shop, product, price) VALUES ('Joe''s Shop', 'Sprite', 4.00);
COMMIT;
-- a) In PostgreSQL, Terminal 1 does not see the new product (Sprite) during this transaction. Both queries show MAX = 3.50 and MIN = 3.50.
-- b) A phantom read happens when a transaction runs the same query twice and sees new rows that another transaction inserted and committed in between.
-- c) The SERIALIZABLE level prevents phantom reads according to the SQL standard (and in PostgreSQL, REPEATABLE READ prevents them too).

-- 3.7 Task 6: Dirty Read Demonstration
-- Terminal 1:
BEGIN TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- Wait for Terminal 2 to UPDATE but NOT commit
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- Wait for Terminal 2 to ROLLBACK
SELECT * FROM products WHERE shop = 'Joe''s Shop';
COMMIT;

-- Terminal 2:
BEGIN;
UPDATE products SET price = 99.99 WHERE product = 'Fanta';
-- Wait here (don't commit yet)
ROLLBACK;
-- a) In PostgreSQL, Terminal 1 did NOT see 99.99 because PostgreSQL treats READ UNCOMMITTED like READ COMMITTED. If a database allowed it, it would be bad because Terminal 1 would use fake data that later disappeared after ROLLBACK.
-- b) A dirty read is when one transaction reads uncommitted changes made by another transaction.
-- c) It should be avoided because uncommitted data can be rolled back at any time, which leads to wrong calculations and broken data integrity.

-- 4. Independent Exercises
-- Exercise 1
DO $$
DECLARE
    bob_balance DECIMAL(10, 2);
BEGIN
    SELECT balance INTO bob_balance FROM accounts WHERE name = 'Bob' FOR UPDATE;

    IF bob_balance >= 200.00 THEN
        UPDATE accounts SET balance = balance - 200.00 WHERE name = 'Bob';
        UPDATE accounts SET balance = balance + 200.00 WHERE name = 'Wally';
        RAISE NOTICE 'Transfer successful!';
    ELSE
        RAISE EXCEPTION 'Insufficient funds for Bob. Current balance: %', bob_balance;
    END IF;
END $$;

-- Exercise 2
BEGIN;

INSERT INTO products (shop, product, price) VALUES ('Joe''s Shop', 'Water', 1.50);
SAVEPOINT sp1;

UPDATE products SET price = 2.00 WHERE product = 'Water';
SAVEPOINT sp2;

DELETE FROM products WHERE product = 'Water';

ROLLBACK TO sp1;
COMMIT;

SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- Final state: In the products table for Joe's Shop, we now have Fanta (3.50), Sprite (4.00), and Water (1.50). The price update to 2.00 and the deletion were cancelled by rolling back to sp1, so Water stayed in the table with its start price of 1.50.

-- Exercise 3
INSERT INTO accounts (name, balance) VALUES ('SharedUser', 100.00);

-- With READ COMMITTED (Problem: balance becomes -60.00):
-- Terminal 1:
BEGIN TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT balance FROM accounts WHERE name = 'SharedUser'; -- Sees 100.00
-- Wait for Terminal 2
UPDATE accounts SET balance = balance - 80.00 WHERE name = 'SharedUser';
COMMIT;

-- Terminal 2:
BEGIN TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT balance FROM accounts WHERE name = 'SharedUser'; -- Sees 100.00
UPDATE accounts SET balance = balance - 80.00 WHERE name = 'SharedUser';
COMMIT;

-- With SERIALIZABLE (Safe: second transaction gets serialization error):
-- Terminal 1:
BEGIN TRANSACTION ISOLATION LEVEL SERIALIZABLE;
SELECT balance FROM accounts WHERE name = 'SharedUser'; -- Sees 100.00
UPDATE accounts SET balance = balance - 80.00 WHERE name = 'SharedUser';
-- Wait before COMMIT
COMMIT;

-- Terminal 2:
BEGIN TRANSACTION ISOLATION LEVEL SERIALIZABLE;
SELECT balance FROM accounts WHERE name = 'SharedUser'; -- Sees 100.00
UPDATE accounts SET balance = balance - 80.00 WHERE name = 'SharedUser';
COMMIT; -- ERROR: could not serialize access due to concurrent update

-- Exercise 4
CREATE TABLE Sells (
    shop VARCHAR(100),
    product VARCHAR(100),
    price DECIMAL(10, 2)
);

INSERT INTO Sells VALUES ('Joe''s Shop', 'Coke', 2.50), ('Joe''s Shop', 'Pepsi', 3.00);

-- Problem without proper transactions (Sally sees MAX < MIN):
-- Sally (Terminal 1 - no transaction):
SELECT MAX(price) FROM Sells WHERE shop = 'Joe''s Shop'; -- Returns 3.00
-- Now Joe runs his updates without a single transaction
SELECT MIN(price) FROM Sells WHERE shop = 'Joe''s Shop'; -- Returns 3.50 (MAX 3.00 < MIN 3.50!)

-- Joe (Terminal 2 - separate auto-committed queries):
DELETE FROM Sells WHERE shop = 'Joe''s Shop';
INSERT INTO Sells VALUES ('Joe''s Shop', 'Fanta', 3.50);

-- Solution using transactions:
-- Joe (Terminal 2):
BEGIN;
DELETE FROM Sells WHERE shop = 'Joe''s Shop';
INSERT INTO Sells VALUES ('Joe''s Shop', 'Fanta', 3.50);
COMMIT;

-- Sally (Terminal 1):
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
SELECT MAX(price) FROM Sells WHERE shop = 'Joe''s Shop'; -- Returns 3.00
SELECT MIN(price) FROM Sells WHERE shop = 'Joe''s Shop'; -- Also returns 2.50 (consistent snapshot)
COMMIT;

-- 5. Questions for Self-Assessment
-- 1. Explain each ACID property with a practical example.
--    Atomicity: All steps happen or none happen. Example: In a bank transfer, taking money from one account and adding it to another must both work, or nothing changes.
--    Consistency: Data always follows database rules. Example: An account balance cannot become negative if there is a CHECK (balance >= 0) rule.
--    Isolation: Parallel transactions do not disturb each other. Example: Two people buying the last concert ticket at the same time will not both get it.
--    Durability: Saved data stays safe even after a crash. Example: After a transfer commits, a sudden power cut will not delete the transfer record.
-- 2. What is the difference between COMMIT and ROLLBACK?
--    COMMIT saves all changes made in the current transaction permanently to the database. ROLLBACK cancels all changes made since the transaction started and returns the database to its previous state.
-- 3. When would you use a SAVEPOINT instead of a full ROLLBACK?
--    I would use a SAVEPOINT in a long transaction when only one recent step has an error, and I want to undo just that step without losing the good work done earlier in the same transaction.
-- 4. Compare and contrast the four SQL isolation levels.
--    READ UNCOMMITTED: Lowest isolation, fastest, allows dirty reads, non-repeatable reads, and phantom reads.
--    READ COMMITTED: Sees only committed data, prevents dirty reads, but allows non-repeatable reads and phantom reads.
--    REPEATABLE READ: Guarantees that reading the same row twice gives the same value, prevents dirty and non-repeatable reads, but allows phantom reads (in SQL standard).
--    SERIALIZABLE: Highest isolation, slowest, runs transactions as if they happen one by one, prevents all anomalies.
-- 5. What is a dirty read and which isolation level allows it?
--    A dirty read is reading data that another transaction has changed but not committed yet. The READ UNCOMMITTED isolation level allows it.
-- 6. What is a non-repeatable read? Give an example scenario.
--    A non-repeatable read happens when a transaction reads the same row twice and gets different values because another transaction updated and committed that row in between. Example: User A checks a product price (10.00), User B changes the price to 15.00 and commits, and User A checks the price again inside the same transaction and sees 15.00.
-- 7. What is a phantom read? Which isolation levels prevent it?
--    A phantom read occurs when a transaction re-runs a query and sees new rows added by another committed transaction. The SERIALIZABLE level prevents it (and REPEATABLE READ also prevents it in PostgreSQL).
-- 8. Why might you choose READ COMMITTED over SERIALIZABLE in a high-traffic application?
--    Because SERIALIZABLE locks more resources and causes many transaction conflicts and retries, which makes the system slow. READ COMMITTED is much faster and handles many users at the same time better.
-- 9. Explain how transactions help maintain database consistency during concurrent access.
--    Transactions group operations into safe units and use isolation rules and locks so users do not overwrite each other's changes or read half-finished data.
-- 10. What happens to uncommitted changes if the database system crashes?
--     All uncommitted changes are automatically rolled back and lost when the database restarts, so only committed data remains.

-- Conclusion
-- In this laboratory work, I learned how SQL transactions work and how they protect data using ACID properties. I practiced controlling transactions with BEGIN, COMMIT, ROLLBACK, and SAVEPOINT to make safe updates and partial rollbacks. Also, I tested different isolation levels (READ UNCOMMITTED, READ COMMITTED, REPEATABLE READ, and SERIALIZABLE) in two terminals and saw how they prevent concurrency problems like dirty reads, non-repeatable reads, and phantom reads.