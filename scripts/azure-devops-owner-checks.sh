# Owner checks for the Azure DevOps adapter. Run in your own terminal (zsh or bash), NOT in an agent session:
#
#     source scripts/azure-devops-owner-checks.sh
#
# Needs curl and jq. Read-only: every request is a GET. The token is read silently into the shell variable
# AZP, is never echoed, never written to a file and never put in a command line (curl reads it from stdin).
# Output is status codes, content types and key names only. Paste the output into your report.
#
# Use a token for ONE organisation with the scope "Code (Read)" and nothing else.

printf 'Token (input is hidden): '
read -rs AZP
printf '\n'
printf 'Organisation name: '
read -r ORG
printf 'Project name (as shown in Azure DevOps): '
read -r PROJECT
printf 'Id (number) of an open pull request in that project that has a build validation: '
read -r PR

# Percent-encode the names for use in a URL (the project may contain a space). Nothing is printed.
ORG_E=$(jq -rn --arg s "$ORG" '$s|@uri')
PROJECT_E=$(jq -rn --arg s "$PROJECT" '$s|@uri')
BASE="https://dev.azure.com/$ORG_E"

# curl with the token as Basic user ":<token>", read from stdin (-K -) so it is not in the process list.
# Redirects are not followed (no -L), so a sign-in redirect shows up as its status code.
# printf is a shell builtin: the token is in no process list and in no temporary file.
azget() { printf 'user = ":%s"\n' "$AZP" | curl -sS --max-time 30 -K - "$@"; }
# If the run is interrupted, the token is removed from this shell too.
trap 'unset AZP; trap - INT' INT
# Print "status content-type" only.
azstatus() { azget -o /dev/null -w '%{http_code} %{content_type}\n' "$1"; }

echo "== a) identity"
# api-version: NOT verified in Microsoft's REST reference (connectionData has no page there).
# 7.1-preview.1 is what a third-party project reports as working (github.com/zloeber/SecretZero pull 62);
# the same report says plain 7.1 is rejected with HTTP 400. If this answers 400, try 7.1-preview or
# no api-version at all and report which one worked.
CD="$BASE/_apis/connectionData?api-version=7.1-preview.1"
azstatus "$CD"
azget "$CD" | jq '{keys: keys, authenticatedUser: (.authenticatedUser | keys), idIs: (.authenticatedUser.id | type)}' 2>/dev/null || echo "(no JSON of the expected shape; see the status line above)"

echo "== b) labels in the pull request list"
# api-version 7.1 is the version of this page in the REST reference (git/pull-requests/get-pull-requests-by-project).
# '\$top' keeps the dollar sign literal. The URL is in double quotes, so the ampersand is not a shell operator.
PRL="$BASE/$PROJECT_E/_apis/git/pullrequests?searchCriteria.status=active&\$top=5&api-version=7.1"
azstatus "$PRL"
PRBODY=$(azget "$PRL")
printf '%s' "$PRBODY" | jq '{count: (.value | length), keys: (.value[0] | keys), hasLabelsKey: (.value | map(has("labels")) | any), labelsTypes: (.value | map(.labels | type) | unique), withLabels: (.value | map(select((.labels // []) | length > 0)) | length)}' 2>/dev/null || echo "(no JSON of the expected shape; see the status line above)"

echo "== c) policy evaluations of pull request $PR"
# The project id is a UUID. It is taken from the answer of b) (a pull request's repository.project.id).
PROJECT_ID=$(printf '%s' "$PRBODY" | jq -r '.value[0].repository.project.id // empty' 2>/dev/null)
if [ -z "$PROJECT_ID" ]; then
  printf "Project id (UUID, from the project's settings): "
  read -r PROJECT_ID
fi
# api-version 7.1-preview.1 is what the REST reference page (policy/evaluations/list) states for this call.
# artifactId template from the same page: vstfs:///CodeReview/CodeReviewId/{projectId}/{pullRequestId}
EV="$BASE/$PROJECT_E/_apis/policy/evaluations?artifactId=vstfs:///CodeReview/CodeReviewId/$PROJECT_ID/$PR&api-version=7.1-preview.1"
azstatus "$EV"
azget "$EV" | jq '[.value[] | {status, typeId: .configuration.type.id, typeName: .configuration.type.displayName, isBlocking: .configuration.isBlocking}]' 2>/dev/null || echo "(no JSON of the expected shape; see the status line above)"

echo "== d) repository list of the organisation (no project)"
# api-version 7.1 as on the REST reference page (git/repositories/list). The sample answer there lacks
# isFork, isDisabled and webUrl; this shows whether real answers carry them.
RL="$BASE/_apis/git/repositories?api-version=7.1"
azstatus "$RL"
azget "$RL" | jq '{count: (.value | length), keys: (.value | map(keys) | add | unique), withWebUrl: (.value | map(select(has("webUrl"))) | length), withIsFork: (.value | map(select(has("isFork"))) | length), withIsDisabled: (.value | map(select(has("isDisabled"))) | length), withProject: (.value | map(select(.project.id != null)) | length)}' 2>/dev/null || echo "(no JSON of the expected shape; see the status line above)"

echo "== e) one pull request in full (the first of b)"
# Shows whether the single pull request carries labels and a description longer than the list's 400 characters.
REPO_ID=$(printf '%s' "$PRBODY" | jq -r '.value[0].repository.id // empty' 2>/dev/null)
PR_ID=$(printf '%s' "$PRBODY" | jq -r '.value[0].pullRequestId // empty' 2>/dev/null)
if [ -n "$REPO_ID" ] && [ -n "$PR_ID" ]; then
  ONE="$BASE/$PROJECT_E/_apis/git/repositories/$REPO_ID/pullrequests/$PR_ID?api-version=7.1"
  azstatus "$ONE"
  azget "$ONE" | jq '{keys: keys, hasLabelsKey: has("labels"), labelCount: ((.labels // []) | length), descriptionLength: ((.description // "") | length), createdByKeys: (.createdBy | keys), reviewerKeys: ((.reviewers // []) | map(keys) | add | unique)}' 2>/dev/null || echo "(no JSON of the expected shape; see the status line above)"
  printf '%s' "$PRBODY" | jq '{listDescriptionLength: ((.value[0].description // "") | length)}' 2>/dev/null
else
  echo "(no open pull request in the answer of b)"
fi

unset AZP ORG PROJECT PR ORG_E PROJECT_E BASE PROJECT_ID CD PRL PRBODY EV RL REPO_ID PR_ID ONE
unset -f azget azstatus
trap - INT
echo "== done (token and names removed from this shell)"
