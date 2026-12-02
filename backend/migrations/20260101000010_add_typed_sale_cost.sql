-- Phase 11: a keypad sale has no product, so no cost price. The owner says
-- once, roughly, how much of every ₱100 typed on the keypad was puhunan, and
-- the figures cost keypad sales at that share. Null until the owner answers;
-- a suggestion from the store's own products is used until then.
ALTER TABLE stores
    ADD COLUMN typed_sale_cost_percent SMALLINT
        CHECK (typed_sale_cost_percent BETWEEN 0 AND 100);
