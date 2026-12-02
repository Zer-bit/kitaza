use chrono::Utc;
use serde_json::json;
use uuid::Uuid;

use crate::features::access::{Actor, Permission};
use crate::features::audit::{AuditAction, AuditEntry, AuditTrail};
use crate::infrastructure::cache::DashboardCache;
use crate::infrastructure::realtime::{EventBroadcaster, RealtimeEvent, RealtimeTopic};
use crate::shared::{ApiError, ApiResult, PageRequest, money_from_f64};

use super::expense_category::ExpenseCategory;
use super::expense_payloads::{ExpenseFilter, ExpenseView, RecordExpenseRequest};
use super::expense_repository::ExpenseRepository;

#[derive(Clone)]
pub struct ExpenseService {
    repository: ExpenseRepository,
    cache: DashboardCache,
    broadcaster: EventBroadcaster,
    audit: AuditTrail,
}

impl ExpenseService {
    pub fn new(
        repository: ExpenseRepository,
        cache: DashboardCache,
        broadcaster: EventBroadcaster,
        audit: AuditTrail,
    ) -> Self {
        Self {
            repository,
            cache,
            broadcaster,
            audit,
        }
    }

    pub async fn record(
        &self,
        store_id: Uuid,
        actor: &Actor,
        request: RecordExpenseRequest,
    ) -> ApiResult<ExpenseView> {
        actor.require(Permission::RecordExpenses)?;

        let category = ExpenseCategory::parse(&request.category)?;
        let description = request
            .description
            .as_deref()
            .map(str::trim)
            .filter(|value| !value.is_empty());

        let expense_id = request.id.unwrap_or_else(Uuid::new_v4);
        let before = self.repository.find(store_id, expense_id).await?;

        let saved = self
            .repository
            .upsert(
                store_id,
                expense_id,
                category.as_str(),
                description,
                money_from_f64(request.amount),
                request.occurred_at.unwrap_or_else(Utc::now),
                actor.staff_id(),
                actor.is_owner(),
            )
            .await?
            .ok_or_else(|| {
                ApiError::Forbidden(
                    "only the owner can change an expense someone else recorded".into(),
                )
            })?;
        let expense = saved.expense;

        let entry = if saved.inserted {
            Some(
                AuditEntry::new(
                    store_id,
                    AuditAction::ExpenseRecorded,
                    expense.id,
                    json!({ "amount": expense.amount, "category": expense.category }),
                )
                .at(expense.occurred_at),
            )
        } else {
            describe_expense_change(store_id, before.as_ref(), &expense)
        };
        if let Some(entry) = entry {
            self.audit.record(actor, entry).await;
        }

        self.cache.invalidate_store(store_id).await;
        self.broadcaster
            .publish(RealtimeEvent::new(
                store_id,
                RealtimeTopic::ExpenseRecorded,
                Some(expense.id),
            ))
            .await;

        Ok(expense)
    }

    pub async fn list(
        &self,
        store_id: Uuid,
        filter: ExpenseFilter,
        page: PageRequest,
    ) -> ApiResult<Vec<ExpenseView>> {
        self.repository.list(store_id, &filter, page).await
    }

    pub async fn remove(&self, store_id: Uuid, actor: &Actor, expense_id: Uuid) -> ApiResult<()> {
        actor.require(Permission::DeleteRecords)?;

        let removed = self
            .repository
            .soft_delete(store_id, expense_id)
            .await?
            .ok_or(ApiError::NotFound("expense"))?;

        self.audit
            .record(
                actor,
                AuditEntry::new(
                    store_id,
                    AuditAction::ExpenseDeleted,
                    expense_id,
                    json!({ "amount": removed.amount, "category": removed.category }),
                ),
            )
            .await;

        self.cache.invalidate_store(store_id).await;
        self.broadcaster
            .publish(RealtimeEvent::new(
                store_id,
                RealtimeTopic::ExpenseRemoved,
                Some(expense_id),
            ))
            .await;

        Ok(())
    }

    pub fn categories(&self) -> Vec<&'static str> {
        ExpenseCategory::all().iter().map(|c| c.as_str()).collect()
    }
}

/// An edit is logged only when what the owner reads changed: the amount or
/// the category. A retried push of the same expense logs nothing.
pub(crate) fn describe_expense_change(
    store_id: Uuid,
    before: Option<&ExpenseView>,
    after: &ExpenseView,
) -> Option<AuditEntry> {
    let before = before?;
    if before.amount == after.amount && before.category == after.category {
        return None;
    }
    Some(AuditEntry::new(
        store_id,
        AuditAction::ExpenseChanged,
        after.id,
        json!({
            "amount": after.amount,
            "previous_amount": before.amount,
            "category": after.category,
        }),
    ))
}

#[cfg(test)]
mod tests {
    use chrono::Utc;
    use rust_decimal::Decimal;
    use uuid::Uuid;

    use super::*;

    fn expense(amount: i64, category: &str, description: Option<&str>) -> ExpenseView {
        ExpenseView {
            id: Uuid::nil(),
            category: category.into(),
            description: description.map(Into::into),
            amount: Decimal::from(amount),
            occurred_at: Utc::now(),
        }
    }

    #[test]
    fn a_new_amount_is_logged_with_the_old_one() {
        let entry = describe_expense_change(
            Uuid::nil(),
            Some(&expense(100, "rent", None)),
            &expense(1_000, "rent", None),
        )
        .expect("an edit");

        assert_eq!(entry.action, AuditAction::ExpenseChanged);
        assert_eq!(entry.details["previous_amount"], json!(Decimal::from(100)));
        assert_eq!(entry.details["amount"], json!(Decimal::from(1_000)));
    }

    #[test]
    fn a_new_category_is_logged() {
        let entry = describe_expense_change(
            Uuid::nil(),
            Some(&expense(100, "other", None)),
            &expense(100, "rent", None),
        );
        assert!(entry.is_some());
    }

    #[test]
    fn a_retried_push_or_a_new_note_logs_nothing() {
        let before = expense(100, "rent", None);
        assert!(describe_expense_change(Uuid::nil(), Some(&before), &before).is_none());
        assert!(
            describe_expense_change(
                Uuid::nil(),
                Some(&before),
                &expense(100, "rent", Some("May"))
            )
            .is_none()
        );
    }

    #[test]
    fn nothing_before_is_not_an_edit() {
        assert!(describe_expense_change(Uuid::nil(), None, &expense(100, "rent", None)).is_none());
    }
}
