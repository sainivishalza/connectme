-- A refund or a chargeback arrives as a charge, not as a subscription. To undo
-- the right plan, each subscription charge is recorded in payments with the
-- subscription it paid for.
ALTER TABLE payments ADD COLUMN stripe_subscription_id VARCHAR(255);
CREATE INDEX idx_payments_subscription ON payments (stripe_subscription_id) WHERE stripe_subscription_id IS NOT NULL;
