-- Phase 11.4: stock is counted per product. On, the app counts it, warns when
-- it runs low and stops a sale of more than is on the shelf. Off is for what
-- nobody counts (ice, load, a scoop of rice): never blocked, never "low".
ALTER TABLE products
    ADD COLUMN track_stock BOOLEAN NOT NULL DEFAULT TRUE;

-- Existing products are on if they have stock or were ever stocked or
-- counted, off otherwise, so nothing sold today is suddenly blocked.
-- updated_at moves so every phone pulls the new value rather than guessing.
UPDATE products p
SET track_stock = FALSE, updated_at = now()
WHERE p.stock_quantity <= 0
  AND NOT EXISTS (
      SELECT 1 FROM stock_movements m
      WHERE m.product_id = p.id
        AND m.movement IN ('stock_in', 'adjustment')
        AND m.deleted_at IS NULL
  );
