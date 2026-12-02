//! What a period's goods cost, the one figure profit depends on, worked out
//! the same way for the dashboard, the reports and the benchmarks.
//!
//! Every sale line is costed once:
//! - a product line at the cost it was sold at, or the product's current cost
//!   price when it was sold before one was set (the line then says 0);
//! - a keypad line, which has no product, at the store's typed-sale share of
//!   its amount: the owner's answer to "of every ₱100 you type, about how
//!   much was puhunan?", or a suggestion until they answer.
//!
//! Stock bought is never an expense in profit: it is counted here, as each
//! item sells. Counting it in both places was the double count of Phase 11.
//!
//! Mirrored in the app's `lib/data/analysis/typed_sale_cost.dart`; the two
//! must agree, or the dashboard would change its figure when a phone syncs.

use rust_decimal::Decimal;
use rust_decimal::prelude::ToPrimitive;
use uuid::Uuid;

use crate::infrastructure::database::PgPool;
use crate::shared::ApiResult;

/// The puhunan share assumed for keypad sales when no product has a cost
/// price to suggest a better one: a typical sari-sari markup of about 25%.
pub const DEFAULT_TYPED_SALE_COST_PERCENT: i16 = 80;

/// The expense category for stock bought. Kept so older phones can still
/// sync one, but never counted in profit.
pub const STOCK_CATEGORY: &str = "inventory";

/// The cost of one sale line, as SQL. `i` is `sale_items`, `p` the line's
/// product (left-joined, so it may be null), and the argument the placeholder
/// holding the typed-sale share. A macro rather than a function so every
/// query that uses it is still one string fixed at compile time.
#[macro_export]
macro_rules! line_cost_sql {
    ($percent:literal) => {
        concat!(
            "CASE
                 WHEN i.product_id IS NULL THEN i.line_total * ",
            $percent,
            "::numeric / 100
                 WHEN i.unit_cost = 0 THEN COALESCE(p.cost_price, 0) * i.quantity
                 ELSE i.unit_cost * i.quantity
             END"
        )
    };
}

/// The cost of one whole sale, as SQL, for a query grouped by sale. A sale
/// with no lines (only ever written directly, never by the API) keeps the
/// cost stored on it, so nothing can count as free for want of lines.
#[macro_export]
macro_rules! sale_cost_sql {
    ($sales:literal, $percent:literal) => {
        concat!(
            "CASE WHEN COUNT(i.id) = 0 THEN ",
            $sales,
            ".cost_amount ELSE SUM(",
            $crate::line_cost_sql!($percent),
            ") END"
        )
    };
}

/// Joins each sale in `sales s` to its lines `i` and their products `p`.
#[macro_export]
macro_rules! costed_lines_join {
    () => {
        "LEFT JOIN sale_items i ON i.sale_id = s.id
         LEFT JOIN products p ON p.id = i.product_id"
    };
}

/// The typed-sale share this store's figures use: the owner's answer, or a
/// suggestion from its own products until there is one.
pub async fn typed_sale_cost_percent(pool: &PgPool, store_id: Uuid) -> ApiResult<i16> {
    let answered: Option<(Option<i16>,)> =
        sqlx::query_as("SELECT typed_sale_cost_percent FROM stores WHERE id = $1")
            .bind(store_id)
            .fetch_optional(pool)
            .await?;
    if let Some((Some(percent),)) = answered {
        return Ok(percent);
    }

    let ratios: Vec<(Decimal, Decimal)> = sqlx::query_as(
        "SELECT cost_price, selling_price FROM products
         WHERE store_id = $1 AND deleted_at IS NULL
           AND cost_price > 0 AND selling_price > 0",
    )
    .bind(store_id)
    .fetch_all(pool)
    .await?;

    Ok(suggest_typed_sale_cost_percent(&ratios))
}

/// The middle cost-to-price share of the store's own products, to the
/// nearest 5, kept between 5 and 95. With no costed product, the default.
pub fn suggest_typed_sale_cost_percent(products: &[(Decimal, Decimal)]) -> i16 {
    let mut shares: Vec<f64> = products
        .iter()
        .filter(|(cost, price)| *cost > Decimal::ZERO && *price > Decimal::ZERO)
        .filter_map(|(cost, price)| (cost / price).to_f64())
        .map(|share| share * 100.0)
        .collect();
    if shares.is_empty() {
        return DEFAULT_TYPED_SALE_COST_PERCENT;
    }

    shares.sort_by(f64::total_cmp);
    let middle = shares.len() / 2;
    let median = if shares.len().is_multiple_of(2) {
        (shares[middle - 1] + shares[middle]) / 2.0
    } else {
        shares[middle]
    };

    ((median / 5.0).round() * 5.0).clamp(5.0, 95.0) as i16
}

#[cfg(test)]
mod tests {
    use super::*;

    fn product(cost: i64, price: i64) -> (Decimal, Decimal) {
        (Decimal::from(cost), Decimal::from(price))
    }

    #[test]
    fn no_costed_product_suggests_the_default() {
        assert_eq!(suggest_typed_sale_cost_percent(&[]), 80);
        assert_eq!(suggest_typed_sale_cost_percent(&[product(0, 20)]), 80);
    }

    #[test]
    fn the_middle_product_decides_to_the_nearest_five() {
        // 75%, 68/75 ≈ 90.7%, 15/20 = 75%: the middle is 75.
        assert_eq!(
            suggest_typed_sale_cost_percent(&[product(15, 20), product(68, 75), product(9, 12)]),
            75
        );
        // Two products: halfway between 70% and 84% is 77%, nearest 5 is 75.
        assert_eq!(
            suggest_typed_sale_cost_percent(&[product(7, 10), product(84, 100)]),
            75
        );
    }

    #[test]
    fn a_strange_price_list_stays_within_bounds() {
        assert_eq!(suggest_typed_sale_cost_percent(&[product(1, 100)]), 5);
        assert_eq!(suggest_typed_sale_cost_percent(&[product(100, 100)]), 95);
    }
}
