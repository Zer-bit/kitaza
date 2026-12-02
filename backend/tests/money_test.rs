#![cfg(feature = "integration")]

//! Phase 11: what an owner reads as "You earned". Every sale counts its
//! puhunan once, keypad sales included, and stock bought is counted when it
//! sells rather than again as an expense.

mod support;

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;
use support::{Owner, TestApp};
use uuid::Uuid;

async fn dashboard(app: &TestApp, owner: &Owner) -> Value {
    let (status, body) = app
        .call(
            Method::GET,
            &format!("/stores/{}/dashboard?period=today", owner.store_id),
            Some(&owner.token),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    body
}

fn amount(summary: &Value, field: &str) -> f64 {
    summary[field]
        .as_f64()
        .unwrap_or_else(|| panic!("{field} in {summary}"))
}

fn product(id: Uuid, name: &str, cost: f64, price: f64) -> Value {
    json!({
        "id": id, "name": name, "cost_price": cost, "selling_price": price,
        "opening_stock": 500, "reorder_level": 0,
    })
}

fn product_sale(product_id: Uuid, quantity: f64) -> Value {
    json!({ "id": Uuid::new_v4(), "items": [
        { "id": Uuid::new_v4(), "product_id": product_id, "quantity": quantity }
    ] })
}

fn keypad_sale(amount: f64) -> Value {
    json!({ "id": Uuid::new_v4(), "items": [
        { "id": Uuid::new_v4(), "unit_price": amount, "quantity": 1 }
    ] })
}

async fn set_typed_share(app: &TestApp, who: &Owner, store: &Owner, percent: i64) -> StatusCode {
    let (status, _) = app
        .call(
            Method::PATCH,
            &format!("/stores/{}", store.store_id),
            Some(&who.token),
            Some(json!({ "typed_sale_cost_percent": percent })),
        )
        .await;
    status
}

#[sqlx::test(migrations = "./migrations")]
async fn stock_bought_is_counted_when_it_sells_not_twice(pool: PgPool) {
    let app = TestApp::new(pool);
    let owner = app.register("example@example.com").await;
    let rice = Uuid::new_v4();

    app.push(
        &owner,
        json!({
            "products": [product(rice, "Rice", 10.0, 13.0)],
            "sales": [product_sale(rice, 100.0)],
            "expenses": [
                { "id": Uuid::new_v4(), "category": "inventory", "amount": 1000 },
                { "id": Uuid::new_v4(), "category": "rent", "amount": 100 },
            ],
            "withdrawals": [{ "id": Uuid::new_v4(), "amount": 150 }],
        }),
    )
    .await;

    let summary = dashboard(&app, &owner).await;
    assert_eq!(amount(&summary, "sales_total"), 1300.0);
    assert_eq!(amount(&summary, "cost_of_goods"), 1000.0);
    assert_eq!(amount(&summary, "expenses_total"), 100.0);
    assert_eq!(amount(&summary, "net_profit"), 200.0);
}

#[sqlx::test(migrations = "./migrations")]
async fn a_keypad_sale_counts_the_stores_puhunan_share(pool: PgPool) {
    let app = TestApp::new(pool);
    let owner = app.register("keypad@example.com").await;

    app.push(&owner, json!({ "sales": [keypad_sale(100.0)] }))
        .await;

    // No product has a cost yet, so the suggestion is the default ₱80.
    let summary = dashboard(&app, &owner).await;
    assert_eq!(amount(&summary, "cost_of_goods"), 80.0);
    assert_eq!(amount(&summary, "net_profit"), 20.0);

    // The owner's answer replaces it, for sales already made too.
    assert_eq!(
        set_typed_share(&app, &owner, &owner, 50).await,
        StatusCode::OK
    );
    let summary = dashboard(&app, &owner).await;
    assert_eq!(amount(&summary, "cost_of_goods"), 50.0);

    let cashier = app.staff(&owner, "Liza", &[]).await;
    assert_eq!(
        set_typed_share(&app, &cashier, &owner, 10).await,
        StatusCode::FORBIDDEN
    );
    assert_eq!(
        set_typed_share(&app, &owner, &owner, 101).await,
        StatusCode::BAD_REQUEST
    );
}

#[sqlx::test(migrations = "./migrations")]
async fn the_suggestion_comes_from_the_stores_own_products(pool: PgPool) {
    let app = TestApp::new(pool);
    let owner = app.register("suggest@example.com").await;

    // Costs at 60% of price: the keypad share follows them.
    app.push(
        &owner,
        json!({
            "products": [product(Uuid::new_v4(), "Soap", 30.0, 50.0)],
            "sales": [keypad_sale(100.0)],
        }),
    )
    .await;

    assert_eq!(
        amount(&dashboard(&app, &owner).await, "cost_of_goods"),
        60.0
    );
}

#[sqlx::test(migrations = "./migrations")]
async fn a_cost_price_added_later_covers_earlier_sales(pool: PgPool) {
    let app = TestApp::new(pool);
    let owner = app.register("later@example.com").await;
    let soap = Uuid::new_v4();

    app.push(
        &owner,
        json!({
            "products": [product(soap, "Soap", 0.0, 15.0)],
            "sales": [product_sale(soap, 4.0)],
        }),
    )
    .await;
    assert_eq!(amount(&dashboard(&app, &owner).await, "cost_of_goods"), 0.0);

    app.push(
        &owner,
        json!({ "products": [product(soap, "Soap", 7.0, 15.0)] }),
    )
    .await;
    assert_eq!(
        amount(&dashboard(&app, &owner).await, "cost_of_goods"),
        28.0
    );
}
