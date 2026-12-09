# Notifiers reference

Quill uses [Noticed](https://github.com/excid3/noticed) to persist notification events and recipient rows. [`NotificationKind`](../../app/notifiers/notification_kind.rb) declares each kind's payload category, inbox visibility, Mixin bot, and optional settings.

## Dispatch and delivery

[`Notifiable#notify!`](../../app/models/concerns/notifiable.rb) dispatches the event with `recipient:`, its required params, and a `record:` that defaults to `self`. Pass a user or a relation of users. Use [`Notifiers::Audience`](../../app/models/concerns/notifiers/audience.rb) for subscriber selection, block filtering where applicable, and comment self-exclusion.

[`ApplicationNotifier`](../../app/notifiers/application_notifier.rb) uses the registry to configure delivery:

- **Inbox:** `web_visible` is written to the recipient row when it is created, from the kind, recipient's web preference, and `should_notify?`. `User#notifications.for_web` queries that stored value; later preference changes apply to new rows.
- **Live web:** Action Cable and [`FlashBroadcast`](../../app/notifiers/delivery_methods/flash_broadcast.rb) both require `web_visible?` and a nonblank message.
- **Mixin:** Delivery requires a Messenger recipient, an enabled Mixin preference, and `should_notify?`. [`DeliveryMethods::MixinBot`](../../app/notifiers/delivery_methods/mixin_bot.rb) renders in the recipient's locale and enqueues `MixinMessages::SendJob`. `RevenueBot` is used when requested and available; otherwise delivery uses `QuillBot`.

Kinds with `settings: true` get separate web and Mixin toggles from [`NotificationSetting`](../../app/models/notification_setting.rb); `position` orders the settings form. A missing settings row or missing key defaults to enabled. `web: false` hides a kind from the web inbox and broadcasts while still allowing Mixin delivery.

## Events by trigger

Notifier classes live in [`app/notifiers/`](../../app/notifiers/). Use the registry for the exhaustive list of kinds and categories.

| Trigger | Notifier | Audience |
| --- | --- | --- |
| First article publication | `ArticlePublishedNotifier` | Author's subscribers |
| Article bought or tipped | `ArticleBoughtNotifier`, `ArticleRewardedNotifier` | Buyer's subscribers |
| Collection listed or bought | `CollectionListedNotifier`, `CollectionBoughtNotifier` | Author's subscribers on listing; buyer's subscribers on purchase |
| New comment or tag | `CommentCreatedNotifier`, `TaggingCreatedNotifier` | Article comment subscribers (excluding the commenter) or tag subscribers, respectively |
| New follow | `SubscribeUserActionCreatedNotifier` | User being followed |
| Buy or tip receipt | `OrderCreatedNotifier` | Buyer |
| Payment created or refunded | `PaymentCreatedNotifier`, `PaymentRefundedNotifier` | Payer |
| Transfer processed | `TransferProcessedNotifier` | Recipient when `should_notify?` allows it |
| Mixin login greeting or Safe registration prompt | `UserConnectedNotifier`, `UserSafeRegistrationNotifier` | User, Mixin only |

`Order#notify` dispatches the follower event and the buyer receipt separately. `OrderCreatedNotifier` derives “bought” or “rewarded” from the order type, and its web link goes to the purchased article or collection.

## Payloads

`ApplicationNotifier` builds the standard `APP_CARD` with `icon_url`, `title` (truncated to 36 characters), `description` (defaults to `message`, truncated to 72), and `action` (from `url`). `PLAIN_TEXT` uses `message` alone. `TransferProcessedNotifier` is a special case: its card uses a Mixin deep link and `shareable: false`; its web `url` is the HTTP snapshot link. Its `should_notify?` suppresses both delivery channels for transfers with no wallet association.

## Add a notifier

1. Add a `NotificationKind` entry. If `settings: true`, give the kind a `position` and add its JSONB column to `notification_settings` with a migration. The registry supplies the form rows, permitted params, and defaults.
2. Subclass `ApplicationNotifier` and declare `notifies :kind_name` and `required_param`. Read the provided values from `params` inside `notification_methods`. Implement `message` and any needed URL or icon; cards also need `title`. Use `should_notify?` for event-specific guards. The base class configures the channels, and Noticed persists rows automatically, so do not add `deliver_by :database`.
3. Add strings to [`config/locales/notifications.<locale>.yml`](../../config/locales/) under `notifiers.<notifier_name>.notification.*`, then wire the event through `notify!`.
4. Add a fixture recipe to `build_notification_delivery!` in [`test/support/notifier_helpers.rb`](../../test/support/notifier_helpers.rb) so the [shared delivery suite](../../test/notifiers/notification_delivery_test.rb) covers the new kind. Use `deliver_notifier!` and `notification_for` for event-specific assertions; `with_mixin_bot_delivery_stub` exercises Mixin payloads without network calls.

Run `bin/rails test test/notifiers` for notifier coverage.
