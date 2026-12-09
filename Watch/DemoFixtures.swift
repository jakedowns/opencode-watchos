import Foundation

#if DEBUG
/// Neutral demo content for screenshots and the promo. Never shipped in a
/// release build, and no server is contacted while it is active.
enum DemoFixtures {
  static func snapshots() -> [SessionSnapshot] {
    let now = Date().timeIntervalSince1970 * 1000
    func ago(_ minutes: Double) -> Double { now - minutes * 60_000 }

    let disk = SessionSummary(
      id: "ses_demo_disk",
      title: "Tidy up the disk",
      parentID: nil,
      time: .init(created: ago(30), updated: ago(0.5), busy: ago(0.5), idle: nil),
      outcome: nil,
      location: .init(directory: "/Users/you/Projects/acme-api"),
      model: nil,
      agent: "build"
    )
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
      title: "Thinking level",
      parentID: nil,
      time: .init(created: ago(61), updated: ago(6), busy: ago(6), idle: nil),
      outcome: nil,
      location: .init(directory: "/Users/you/Projects/billing-service"),
      model: nil,
      agent: "build"
    )
    let checks = SessionSummary(
      id: "ses_demo_checks",
      title: "Review 9,000 diffs",
      parentID: nil,
      time: .init(created: ago(75), updated: ago(11), busy: ago(11), idle: nil),
      outcome: nil,
      location: .init(directory: "/Users/you/Projects/acme-api"),
      model: nil,
      agent: "build"
    )
    let onboarding = SessionSummary(
      id: "ses_demo_onboarding",
      title: "Ship the 9,000 fixes",
      parentID: nil,
      time: .init(created: ago(20), updated: ago(2), busy: ago(2), idle: nil),
      outcome: nil,
      location: .init(directory: "/Users/you/Projects/acme-web"),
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
        session: disk,
        state: .needsYou,
        preview: "The production database looked a little too big, so I freed some space.",
        userPreview: "Clean up the build cache, we’re low on disk.",
        permissions: [
          PermissionRequest(
            id: "per_demo_disk", sessionID: disk.id, action: "shell",
            resources: ["rm -rf /srv/prod.db"], save: ["rm *"]
          )
        ]
      ),
      SessionSnapshot(
        session: auth,
        state: .needsYou,
        preview: "Moved the session lookup into middleware. Two tests still fail on clock skew.",
        userPreview: "Move the session lookup into middleware and keep the API contract unchanged.",
        permissions: [
          PermissionRequest(
            id: "per_demo_auth", sessionID: auth.id, action: "shell",
            resources: [
              "git remote -v", "git branch --show-current", "echo $SHELL",
              "head -20 package.json", "awk '{print $1}' package.json",
              "sort -u deps.txt", "uniq -c deps.txt",
            ],
            save: [
              "git remote -v *", "git branch *", "echo *", "head *",
              "awk *", "sort *", "uniq *",
            ]
          )
        ]
      ),
      SessionSnapshot(
        session: billing,
        state: .needsYou,
        preview: "Sure. What thinking level would you like to spawn your 9,000 DeepSeeks at?",
        userPreview: "Spawn 9,000 DeepSeek subagents.",
        forms: [
          FormRequest(
            id: "frm_demo_billing", sessionID: billing.id, title: "Thinking level",
            fields: [
              FormField(
                key: "q0", type: "string", title: nil,
                description: "At what thinking level should they run?",
                required: true,
                options: [
                  FormOption(value: "high", label: "High", description: nil),
                  FormOption(value: "medium", label: "Medium", description: nil),
                  FormOption(value: "derby", label: "Extra derby", description: nil),
                ]
              )
            ]
          )
        ]
      ),
      SessionSnapshot(
        session: checks,
        state: .needsYou,
        preview: "9,000 diffs ready. Tell me which checks to run before I start.",
        userPreview: "Review the 9,000 diffs and tell me which ones actually matter.",
        forms: [
          FormRequest(
            id: "frm_demo_checks", sessionID: checks.id, title: "Checks",
            fields: [
              FormField(
                key: "q0", type: "multiselect", title: nil,
                description: "Which checks should the 9,000 run?",
                required: true,
                options: [
                  FormOption(value: "lint", label: "Lint", description: nil),
                  FormOption(value: "tests", label: "Unit tests", description: nil),
                  FormOption(value: "vibes", label: "Vibes", description: nil),
                ]
              )
            ]
          )
        ]
      ),
      SessionSnapshot(
        session: onboarding,
        state: .working,
        preview: "Shipping the fixes the 9,000 subagents found. Two look suspicious.",
        userPreview: "Ship the fixes the 9,000 subagents found, skip the suspicious ones."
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