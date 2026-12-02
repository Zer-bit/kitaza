use chrono::Utc;
use serde_json::json;
use uuid::Uuid;

use crate::features::access::Actor;
use crate::features::audit::{AuditAction, AuditEntry, AuditTrail};
use crate::features::products::foreign_id;
use crate::infrastructure::cache::DashboardCache;
use crate::infrastructure::realtime::{EventBroadcaster, RealtimeEvent, RealtimeTopic};
use crate::shared::{ApiError, ApiResult, PageRequest, money_from_f64};

use super::withdrawal_payloads::{RecordWithdrawalRequest, WithdrawalView};
use super::withdrawal_repository::WithdrawalRepository;

/// Money the owner takes out for personal use. Tracked separately from
/// expenses so profit stays honest: a withdrawal reduces cash, not profit.
#[derive(Clone)]
pub struct WithdrawalService {
    repository: WithdrawalRepository,
    cache: DashboardCache,
    broadcaster: EventBroadcaster,
    audit: AuditTrail,
}

impl WithdrawalService {
    pub fn new(
        repository: WithdrawalRepository,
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

    /// Withdrawals are the owner's own money, so only the owner records them.
    pub async fn record(
        &self,
        store_id: Uuid,
        actor: &Actor,
        request: RecordWithdrawalRequest,
    ) -> ApiResult<WithdrawalView> {
        actor.require_owner()?;

        let reason = request
            .reason
            .as_deref()
            .map(str::trim)
            .filter(|value| !value.is_empty());

        let withdrawal_id = request.id.unwrap_or_else(Uuid::new_v4);
        let before = self.repository.find(store_id, withdrawal_id).await?;

        let (withdrawal, inserted) = self
            .repository
            .upsert(
                store_id,
                withdrawal_id,
                money_from_f64(request.amount),
                reason,
                request.occurred_at.unwrap_or_else(Utc::now),
            )
            .await?
            .ok_or_else(foreign_id)?;

        let entry = if inserted {
            Some(
                AuditEntry::new(
                    store_id,
                    AuditAction::WithdrawalRecorded,
                    withdrawal.id,
                    json!({ "amount": withdrawal.amount }),
                )
                .at(withdrawal.occurred_at),
            )
        } else {
            describe_withdrawal_change(store_id, before.as_ref(), &withdrawal)
        };
        if let Some(entry) = entry {
            self.audit.record(actor, entry).await;
        }

        self.cache.invalidate_store(store_id).await;
        self.broadcaster
            .publish(RealtimeEvent::new(
                store_id,
                RealtimeTopic::WithdrawalRecorded,
                Some(withdrawal.id),
            ))
            .await;

        Ok(withdrawal)
    }

    pub async fn list(&self, store_id: Uuid, page: PageRequest) -> ApiResult<Vec<WithdrawalView>> {
        self.repository.list(store_id, page).await
    }

    pub async fn remove(
        &self,
        store_id: Uuid,
        actor: &Actor,
        withdrawal_id: Uuid,
    ) -> ApiResult<()> {
        actor.require_owner()?;

        let removed = self
            .repository
            .soft_delete(store_id, withdrawal_id)
            .await?
            .ok_or(ApiError::NotFound("withdrawal"))?;

        self.audit
            .record(
                actor,
                AuditEntry::new(
                    store_id,
                    AuditAction::WithdrawalDeleted,
                    withdrawal_id,
                    json!({ "amount": removed.amount }),
                ),
            )
            .await;

        self.cache.invalidate_store(store_id).await;
        Ok(())
    }
}

/// Logged only when the amount changed; a retried push logs nothing.
pub(crate) fn describe_withdrawal_change(
    store_id: Uuid,
    before: Option<&WithdrawalView>,
    after: &WithdrawalView,
) -> Option<AuditEntry> {
    let before = before?;
    if before.amount == after.amount {
        return None;
    }
    Some(AuditEntry::new(
        store_id,
        AuditAction::WithdrawalChanged,
        after.id,
        json!({ "amount": after.amount, "previous_amount": before.amount }),
    ))
}

#[cfg(test)]
mod tests {
    use chrono::Utc;
    use rust_decimal::Decimal;
    use uuid::Uuid;

    use super::*;

    fn withdrawal(amount: i64) -> WithdrawalView {
        WithdrawalView {
            id: Uuid::nil(),
            amount: Decimal::from(amount),
            reason: None,
            occurred_at: Utc::now(),
        }
    }

    #[test]
    fn a_new_amount_is_logged_with_the_old_one() {
        let entry =
            describe_withdrawal_change(Uuid::nil(), Some(&withdrawal(150)), &withdrawal(500))
                .expect("an edit");

        assert_eq!(entry.action, AuditAction::WithdrawalChanged);
        assert_eq!(entry.details["previous_amount"], json!(Decimal::from(150)));
    }

    #[test]
    fn the_same_amount_again_logs_nothing() {
        let same = withdrawal(150);
        assert!(describe_withdrawal_change(Uuid::nil(), Some(&same), &same).is_none());
        assert!(describe_withdrawal_change(Uuid::nil(), None, &same).is_none());
    }
}
