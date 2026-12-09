import Foundation

#if DEBUG
/// Neutral demo content for screenshots and the promo. Never shipped in a
/// release build, and no server is contacted while it is active.
enum DemoFixtures {
  static func snapshots() -> [SessionSnapshot] {
    let now = Date().timeIntervalSince1970 * 1000
    func ago(_ minutes: Double) -> Double { now - minutes * 60_000 }

    let auth = SessionSummary(
      id: "ses_demo_auth",
      title: "Refactor auth middleware",
      parentID: nil,
      time: .init(created: ago(48), updated: ago(1), busy: ago(1), idle: nil),
      outcome: nil,
      location: .init(directory: "/Users/you/Projects/acme-api"),
      model: nil,
      agent: "build"
    )
    let billing = SessionSummary(
      id: "ses_demo_billing",
      title: "Upgrade billing API",
      parentID: nil,
      time: .init(created: ago(61), updated: ago(6), busy: ago(6), idle: nil),
      outcome: nil,
      location: .init(directory: "/Users/you/Projects/billing-service"),
      model: nil,
      agent: "build"
    )
    let onboarding = SessionSummary(
      id: "ses_demo_onboarding",
      title: "Polish onboarding copy",
      parentID: nil,
      time: .init(created: ago(20), updated: ago(2), busy: ago(2), idle: nil),
      outcome: nil,
      location: .init(directory: "/Users/you/Projects/acme-web"),
      model: nil,
      agent: "build"
    )
    let checks = SessionSummary(
      id: "ses_demo_checks",
      title: "Nightly checks",
      parentID: nil,
      time: .init(created: ago(75), updated: ago(11), busy: ago(11), idle: nil),
      outcome: nil,
      location: .init(directory: "/Users/you/Projects/acme-api"),
      model: nil,
      agent: "build"
    )
    let checkout = SessionSummary(
      id: "ses_demo_checkout",
      title: "Fix flaky checkout test",
      parentID: nil,
      time: .init(created: ago(90), updated: ago(30), busy: ago(44), idle: ago(30)),
      outcome: "succeeded",
      location: .init(directory: "/Users/you/Projects/acme-web"),
      model: nil,
      agent: "build"
    )

    return [
      SessionSnapshot(
        session: auth,
        state: .needsYou,
        preview: "Moved the session lookup into middleware. Two tests still fail on clock skew.",
        userPreview: "Move the session lookup into middleware and keep the API contract unchanged.",
        permissions: [
          // `save` carries the glob patterns an "always" approval persists;
          // the real server sends one per resource.
          PermissionRequest(
            id: "per_demo_auth", sessionID: auth.id, action: "shell",
            resources: [
              "git remote -v", "git branch --show-current", "echo $SHELL",
              "head -20 package.json", "awk '{print $1}' package.json",
              "sort -u names.txt", "uniq -c list.txt",
            ],
            save: ["git remote -v *", "git branch *", "echo *", "head *", "awk *", "sort *", "uniq *"]
          )
        ]
      ),
      SessionSnapshot(
        session: billing,
        state: .needsYou,
        preview: "The invoice endpoint is wired up. Pick an environment and I’ll deploy it.",
        userPreview: "Wire up the invoice endpoint and deploy it once the tests pass.",
        forms: [
          FormRequest(
            id: "frm_demo_billing", sessionID: billing.id, title: "Deploy",
            fields: [
              FormField(
                key: "q0", type: "string", title: nil,
                description: "Where should I deploy?",
                required: true,
                options: [
                  FormOption(value: "staging", label: "Staging", description: nil),
                  FormOption(value: "production", label: "Production", description: nil),
                ]
              )
            ]
          )
        ]
      ),
      SessionSnapshot(
        session: checks,
        state: .needsYou,
        preview: "The suite is queued. Tell me which checks to run before I start.",
        userPreview: "Run the nightly checks before I merge.",
        forms: [
          FormRequest(
            id: "frm_demo_checks", sessionID: checks.id, title: "Checks",
            fields: [
              FormField(
                key: "q0", type: "multiselect", title: nil,
                description: "Which checks to run?",
                required: true,
                options: [
                  FormOption(value: "lint", label: "Lint", description: nil),
                  FormOption(value: "tests", label: "Unit tests", description: nil),
                  FormOption(value: "types", label: "Typecheck", description: nil),
                ]
              )
            ]
          )
        ]
      ),
      SessionSnapshot(
        session: onboarding,
        state: .working,
        preview: "Rewriting the empty state and the first-run checklist.",
        userPreview: "Make the first-run copy warmer and simplify the empty state."
      ),
      SessionSnapshot(
        session: checkout,
        state: .idle,
        preview: "Pinned the clock in the test harness; the suite is green again.",
        userPreview: "The checkout test is flaky on CI again — can you pin the clock?"
      ),
    ]
  }
}
#endif
