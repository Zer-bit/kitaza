#![cfg(feature = "integration")]

//! Phase 11.4: stock is counted per product. A counted item is blocked at the
//! counter by the phone, never by the server; an uncounted one is never
//! blocked and never "low".

mod support;

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;
use support::{Owner, TestApp};
use uuid::Uuid;

async fn product(app: &TestApp, owner: &Owner, id: Uuid) -> Value {
    let (status, body) = app
        .call(
            Method::GET,
            &format!("/stores/{}/products/{id}", owner.store_id),
            Some(&owner.token),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    body
}

fn item(id: Uuid, name: &str, opening: f64, extra: Value) -> Value {
    let mut row = json!({
        "id": id, "name": name, "cost_price": 5, "selling_price": 10,
        "opening_stock": opening, "reorder_level": 3,
    });
    row.as_object_mut()
        .unwrap()
        .extend(extra.as_object().unwrap().clone());
    row
}

#[sqlx::test(migrations = "./migrations")]
async fn a_new_product_is_counted_only_if_it_opens_with_stock(pool: PgPool) {
    let app = TestApp::new(pool);
    let owner = app.register("example@example.com").await;
    let (soap, ice) = (Uuid::new_v4(), Uuid::new_v4());

    app.push(
        &owner,
        json!({ "products": [
            item(soap, "Soap", 12.0, json!({})),
            item(ice, "Ice", 0.0, json!({})),
        ] }),
    )
    .await;

    assert_eq!(product(&app, &owner, soap).await["track_stock"], true);
    assert_eq!(product(&app, &owner, ice).await["track_stock"], false);
}

#[sqlx::test(migrations = "./migrations")]
async fn an_older_phone_cannot_undo_the_owner_choice(pool: PgPool) {
    let app = TestApp::new(pool);
    let owner = app.register("example@example.com").await;
    let load = Uuid::new_v4();

    app.push(
        &owner,
        json!({ "products": [item(load, "Load", 10.0, json!({ "track_stock": false }))] }),
    )
    .await;
    assert_eq!(product(&app, &owner, load).await["track_stock"], false);

    // A phone from before Phase 11.4 sends the product without the field.
    app.push(
        &owner,
        json!({ "products": [item(load, "Load ₱50", 0.0, json!({}))] }),
    )
    .await;
    let saved = product(&app, &owner, load).await;
    assert_eq!(saved["name"], "Load ₱50");
    assert_eq!(saved["track_stock"], false);
}

#[sqlx::test(migrations = "./migrations")]
async fn a_synced_sale_past_zero_is_kept_not_refused(pool: PgPool) {
    // Two phones offline can both sell the last one. The sale happened; the
    // count goes below zero and the owner is asked to recount.
    let app = TestApp::new(pool);
    let owner = app.register("example@example.com").await;
    let coke = Uuid::new_v4();
    app.push(
        &owner,
        json!({ "products": [item(coke, "Coke", 2.0, json!({ "track_stock": true }))] }),
    )
    .await;

    let (applied, rejected) = app
        .push_verdicts(
            &owner,
            json!({ "sales": [{ "id": Uuid::new_v4(), "items": [
                { "id": Uuid::new_v4(), "product_id": coke, "quantity": 3 }
            ] }] }),
        )
        .await;

    assert_eq!(applied.len(), 1, "{rejected:?}");
    assert!(rejected.is_empty());
    assert_eq!(app.stock_of(&owner, coke).await, -1.0);
}

#[sqlx::test(migrations = "./migrations")]
async fn only_counted_items_are_ever_low(pool: PgPool) {
    let app = TestApp::new(pool);
    let owner = app.register("example@example.com").await;
    let (rice, ice) = (Uuid::new_v4(), Uuid::new_v4());
    app.push(
        &owner,
        json!({ "products": [
            item(rice, "Rice", 2.0, json!({ "track_stock": true })),
            item(ice, "Ice", 0.0, json!({ "track_stock": false })),
        ] }),
    )
    .await;

    let (status, low) = app
        .call(
            Method::GET,
            &format!("/stores/{}/products/low-stock", owner.store_id),
            Some(&owner.token),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    let names: Vec<&str> = low
        .as_array()
        .or_else(|| low["items"].as_array())
        .unwrap()
        .iter()
        .map(|row| row["name"].as_str().unwrap())
        .collect();
    assert_eq!(names, ["Rice"]);

    let (_, dashboard) = app
        .call(
            Method::GET,
            &format!("/stores/{}/dashboard?period=today", owner.store_id),
            Some(&owner.token),
            None,
        )
        .await;
    assert_eq!(dashboard["low_stock_count"], 1);
}

#[sqlx::test(migrations = "./migrations")]
async fn existing_products_start_counted_only_if_ever_stocked(pool: PgPool) {
    // The migration runs on an empty database here, so its backfill is run
    // again over rows that look like an existing store's.
    let app = TestApp::new(pool.clone());
    let owner = app.register("example@example.com").await;
    let (sold_out, never_counted, on_shelf) = (Uuid::new_v4(), Uuid::new_v4(), Uuid::new_v4());

    for (id, stock) in [(sold_out, 0), (never_counted, 0), (on_shelf, 4)] {
        sqlx::query(
            "INSERT INTO products (id, store_id, name, stock_quantity, track_stock)
             VALUES ($1, $2, 'item', $3, TRUE)",
        )
        .bind(id)
        .bind(owner.store_id)
        .bind(rust_decimal::Decimal::from(stock))
        .execute(&pool)
        .await
        .unwrap();
    }
    sqlx::query(
        "INSERT INTO stock_movements (id, store_id, product_id, movement, quantity)
         VALUES ($1, $2, $3, 'stock_in', 6)",
    )
    .bind(Uuid::new_v4())
    .bind(owner.store_id)
    .bind(sold_out)
    .execute(&pool)
    .await
    .unwrap();

    let migration = include_str!("../migrations/20260101000011_add_track_stock.sql");
    let backfill = &migration[migration.find("UPDATE products").unwrap()..];
    sqlx::raw_sql(backfill).execute(&pool).await.unwrap();

    for (id, counted) in [(sold_out, true), (never_counted, false), (on_shelf, true)] {
        assert_eq!(product(&app, &owner, id).await["track_stock"], counted);
    }
}

#[sqlx::test(migrations = "./migrations")]
async fn a_deleted_product_frees_its_barcode(pool: PgPool) {
    // Phase 12.4: deleting an item and adding it again with the same code
    // must not be refused as a duplicate barcode.
    let app = TestApp::new(pool);
    let owner = app.register("example@example.com").await;
    let (old, new) = (Uuid::new_v4(), Uuid::new_v4());
    let code = json!({ "barcode": "4801981116072" });

    app.push(
        &owner,
        json!({ "products": [item(old, "Coke", 5.0, code.clone())] }),
    )
    .await;
    let (applied, rejected) = app
        .push_verdicts(
            &owner,
            json!({ "deletions": [{ "entity": "product", "id": old }] }),
        )
        .await;
    assert_eq!(applied.len(), 1, "{rejected:?}");

    let (applied, rejected) = app
        .push_verdicts(
            &owner,
            json!({ "products": [item(new, "Coke 1.5L", 5.0, code)] }),
        )
        .await;
    assert_eq!(applied.len(), 1, "{rejected:?}");
    assert_eq!(product(&app, &owner, new).await["barcode"], "4801981116072");
}
