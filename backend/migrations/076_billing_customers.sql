-- One Stripe customer per member, remembered from their first checkout so later
-- checkouts reuse it (saved cards, one customer record) and the member can open
-- Stripe's billing portal to update a card.
CREATE TABLE billing_customers (
  user_id            UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  stripe_customer_id VARCHAR(255) NOT NULL UNIQUE,
  created_at         TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
