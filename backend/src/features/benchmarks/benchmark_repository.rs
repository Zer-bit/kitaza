use serde::Serialize;
use sqlx::FromRow;
use uuid::Uuid;

use crate::features::costing;
use crate::infrastructure::database::PgPool;
use crate::shared::ApiResult;

/// The last month of trading, the window every comparison is made over.
const WINDOW_DAYS: i32 = 30;

/// One store's month, as the comparison sees it.
#[derive(Debug, Clone, Copy, FromRow, Serialize)]
pub struct StoreMonth {
    pub sales_total: f64,
    pub cost_total: f64,
    pub expense_total: f64,
    pub sale_count: i64,
}

impl StoreMonth {
    pub fn margin_percent(&self) -> Option<f64> {
        (self.sales_total > 0.0)
            .then(|| (self.sales_total - self.cost_total) / self.sales_total * 100.0)
    }

    pub fn expense_percent(&self) -> Option<f64> {
        (self.sales_total > 0.0).then(|| self.expense_total / self.sales_total * 100.0)
    }

    pub fn daily_sales(&self) -> f64 {
        self.sales_total / f64::from(WINDOW_DAYS)
    }

    /// Enough trading to be worth comparing, in either direction.
    pub fn is_trading(&self) -> bool {
        self.sale_count >= 20 && self.sales_total > 0.0
    }
}

/// Stores are only ever compared with stores of the same kind and roughly
/// the same size: a carinderia and a sari-sari store keep different margins,
/// and so do a stall and a shop.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum SizeBand {
    Small,
    Medium,
    Large,
}

impl SizeBand {
    pub fn of(monthly_sales: f64) -> Self {
        match monthly_sales {
            sales if sales < 30_000.0 => SizeBand::Small,
            sales if sales < 150_000.0 => SizeBand::Medium,
            _ => SizeBand::Large,
        }
    }

    pub fn bounds(self) -> (f64, f64) {
        match self {
            SizeBand::Small => (0.0, 30_000.0),
            SizeBand::Medium => (30_000.0, 150_000.0),
            SizeBand::Large => (150_000.0, f64::INFINITY),
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            SizeBand::Small => "small",
            SizeBand::Medium => "medium",
            SizeBand::Large => "large",
        }
    }
}

/// The middle of the pack, and how many stores are in it.
#[derive(Debug, Clone, Copy, FromRow)]
pub struct PeerMedians {
    pub sample_size: i64,
    pub margin_percent: Option<f64>,
    pub expense_percent: Option<f64>,
    pub daily_sales: Option<f64>,
}

#[derive(Clone)]
pub struct BenchmarkRepository {
    pool: PgPool,
}

impl BenchmarkRepository {
    pub fn new(pool: PgPool) -> Self {
        Self { pool }
    }

    pub async fn store_month(&self, store_id: Uuid) -> ApiResult<StoreMonth> {
        let typed_share = costing::typed_sale_cost_percent(&self.pool, store_id).await?;
        let query: &str = concat!(
            "SELECT
                 COALESCE((SELECT SUM(total_amount) FROM sales
                           WHERE store_id = $1 AND deleted_at IS NULL
                             AND occurred_at >= now() - make_interval(days => $2)), 0)::float8
                     AS sales_total,
                 COALESCE((SELECT SUM(cost) FROM (
                               SELECT ",
            crate::sale_cost_sql!("s", "$3"),
            " AS cost
                               FROM sales s
                               ",
            crate::costed_lines_join!(),
            "
                               WHERE s.store_id = $1 AND s.deleted_at IS NULL
                                 AND s.occurred_at >= now() - make_interval(days => $2)
                               GROUP BY s.id) costed), 0)::float8
                     AS cost_total,
                 COALESCE((SELECT SUM(amount) FROM expenses
                           WHERE store_id = $1 AND deleted_at IS NULL
                             AND occurred_at >= now() - make_interval(days => $2)
                             AND category <> $4), 0)::float8
                     AS expense_total,
                 COALESCE((SELECT COUNT(*) FROM sales
                           WHERE store_id = $1 AND deleted_at IS NULL
                             AND occurred_at >= now() - make_interval(days => $2)), 0)
                     AS sale_count"
        );
        let month = sqlx::query_as::<_, StoreMonth>(query)
            .bind(store_id)
            .bind(WINDOW_DAYS)
            .bind(typed_share)
            .bind(costing::STOCK_CATEGORY)
            .fetch_one(&self.pool)
            .await?;

        Ok(month)
    }

    /// The medians of every other store of this kind and size that shares
    /// its figures. The asking store is left out, so an owner is compared
    /// with others rather than partly with themselves.
    pub async fn peer_medians(
        &self,
        store_id: Uuid,
        business_type: &str,
        band: SizeBand,
    ) -> ApiResult<PeerMedians> {
        let (lower, upper) = band.bounds();
        // Another store's keypad share is its owner's answer, or the default
        // until they give one: suggesting one per peer on every request would
        // cost far more than the difference it makes to a median.
        let query: &str = concat!(
            "WITH peers AS (
                 SELECT s.id,
                        COALESCE(sales.total, 0)::float8   AS sales_total,
                        COALESCE(sales.cost, 0)::float8    AS cost_total,
                        COALESCE(spend.total, 0)::float8   AS expense_total,
                        COALESCE(sales.entries, 0)         AS sale_count
                 FROM stores s
                 LEFT JOIN LATERAL (
                     SELECT SUM(costed.total) AS total, SUM(costed.cost) AS cost,
                            COUNT(*) AS entries
                     FROM (
                         SELECT sa.total_amount AS total,
                                ",
            crate::sale_cost_sql!("sa", "COALESCE(s.typed_sale_cost_percent, $6)"),
            " AS cost
                         FROM sales sa
                         LEFT JOIN sale_items i ON i.sale_id = sa.id
                         LEFT JOIN products p ON p.id = i.product_id
                         WHERE sa.store_id = s.id AND sa.deleted_at IS NULL
                           AND sa.occurred_at >= now() - make_interval(days => $3)
                         GROUP BY sa.id
                     ) costed
                 ) sales ON TRUE
                 LEFT JOIN LATERAL (
                     SELECT SUM(amount) AS total FROM expenses
                     WHERE store_id = s.id AND deleted_at IS NULL
                       AND occurred_at >= now() - make_interval(days => $3)
                       AND category <> $7
                 ) spend ON TRUE
                 WHERE s.share_benchmarks
                   AND s.id <> $1
                   AND s.business_type = $2
             ),
             trading AS (
                 SELECT * FROM peers
                 WHERE sale_count >= 20 AND sales_total > 0
                   AND sales_total >= $4 AND ($5 = 0 OR sales_total < $5)
             )
             SELECT count(*) AS sample_size,
                    percentile_cont(0.5) WITHIN GROUP (
                        ORDER BY (sales_total - cost_total) / sales_total * 100) AS margin_percent,
                    percentile_cont(0.5) WITHIN GROUP (
                        ORDER BY expense_total / sales_total * 100) AS expense_percent,
                    percentile_cont(0.5) WITHIN GROUP (
                        ORDER BY sales_total / $3::float8) AS daily_sales
             FROM trading"
        );
        let medians = sqlx::query_as::<_, PeerMedians>(query)
            .bind(store_id)
            .bind(business_type)
            .bind(WINDOW_DAYS)
            .bind(lower)
            .bind(if upper.is_finite() { upper } else { 0.0 })
            .bind(costing::DEFAULT_TYPED_SALE_COST_PERCENT)
            .bind(costing::STOCK_CATEGORY)
            .fetch_one(&self.pool)
            .await?;

        Ok(medians)
    }

    pub async fn business_type_of(&self, store_id: Uuid) -> ApiResult<String> {
        let (business_type,): (String,) =
            sqlx::query_as("SELECT business_type FROM stores WHERE id = $1")
                .bind(store_id)
                .fetch_one(&self.pool)
                .await?;

        Ok(business_type)
    }
}
