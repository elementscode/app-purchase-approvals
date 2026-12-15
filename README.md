![Purchase Approvals: Finance's list of every request, with the requests waiting on finance above it and a tab for each status.](.github/purchase-approvals.png)

# Purchase Approvals

An open source purchase approval app for a company, with requests that carry a quote, approvals by department heads and finance, quarterly department budgets and a spend view for finance. Use the purchase approval app as it is, or ask an AI agent such as Claude Code for each change your company needs.

**[Run the purchase approval app on your machine](https://elements.dev/apps/purchase-approvals)**

The app's code is open source and MIT licensed. You pay for the Elements tooling, and a free trial gets you started. Need help? Write to hello@elements.dev.

## Features

- **Purchase requests.** An employee saves a draft, attaches a quote and submits the request with its vendor, category, amount and reason.
- **Approval chain.** A request of $1,000 or less needs the department head. A larger request needs the department head and then finance.
- **Decisions and comments.** An approver approves or rejects a request with a comment. Rejecting requires a comment.
- **Department budgets.** Each request page shows its department's quarterly budget and warns when approving the pending requests would go over it.
- **Finance view.** Finance sees spend by department and by category, searches every request and exports the requests as a CSV file.
- **Decision emails.** The next approver gets an email when a request needs approval, and the requester gets an email on each decision.

## Elements

You continue building the purchase approval app with your own AI agent and the Elements tooling.

Elements is a build server, full stack framework, Postgres database and deployment, engineered as one system. This purchase approval app is built with these parts of Elements:

- **Channels.** Each change to a request reaches every open list, request page, budget and finance total, so a decision shows on the requester's screen.
- **Sign-in and sessions.** Employee, department head and finance accounts decide which requests each person sees and which pages open.
- **Jobs.** A background job sends each needs-approval email and decision email.
- **Email.** The needs-approval email and the decision email.
- **RPC functions.** The browser calls server functions directly, such as the function that saves a request with its quote file.
- **Migrations.** SQL files define the tables and the sample requests, and the build applies each file.

The build server checks the agent's work as the agent builds: it type checks the server and browser code, applies migrations and reports each error to the agent. A security mistake, such as calling a server-only function from the browser, is a compile error. The agent reads the report and fixes its own mistakes before it tells you a feature is done. The same checks run on every feature you ask for next.
