"""Check-state failure and lazy-registration regressions for pr-review-loop."""
import json

from script_fixtures import ScriptCase

HEAD = "b" * 40
PR = "/repos/acme/demo/pulls/7"
STATUS = "/repos/acme/demo/commits/" + HEAD + "/status"
RUNS = "/repos/acme/demo/commits/" + HEAD + "/check-runs"


def pr_body():
    return {"number": 7, "html_url": "https://example.test/pull/7", "state": "open",
            "head": {"sha": HEAD, "ref": "feature/x"}}


class PrFeedbackStateContracts(ScriptCase):
    def api_responses(self, status_response, run_response):
        return {
            "GET /user": {"login": "tester"},
            "GET " + PR: pr_body(),
            "GET " + STATUS: status_response,
            "GET " + RUNS: run_response,
            "GET " + PR + "/comments?per_page=100": [],
            "GET " + PR + "/reviews?per_page=100": [],
            "GET /repos/acme/demo/issues/7/comments?per_page=100": [],
        }

    def run_state(self, *args):
        return self.run_script("pr-review-loop", "pr-feedback-state.sh", "acme", "demo", 7, *args)

    def assert_fails_closed(self, result, error):
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, "")
        self.assertIn(error, result.stderr)
        self.assertNotIn("invalid JSON text passed to --argjson", result.stderr)

    def test_status_api_errors_fail_closed_with_github_error(self):
        for label, response, error in [
            ("http", {"_status": 1, "_stderr": "gh: Not Found (HTTP 404)\n"}, "Not Found"),
            ("transport", {"_status": 1, "_stdout": "", "_stderr": "gh: network unavailable\n"}, "network unavailable"),
        ]:
            with self.subTest(label=label):
                self.respond(self.api_responses(response, {"check_runs": []}))
                self.assert_fails_closed(self.run_state(), error)

    def test_check_run_api_errors_fail_closed_with_github_error(self):
        for label, response, error in [
            ("http", {"_status": 1, "_stderr": "gh: Not Found (HTTP 404)\n"}, "Not Found"),
            ("transport", {"_status": 1, "_stdout": "", "_stderr": "gh: network unavailable\n"}, "network unavailable"),
        ]:
            with self.subTest(label=label):
                self.respond(self.api_responses({"statuses": []}, response))
                self.assert_fails_closed(self.run_state(), error)

    def snapshot(self, *args):
        result = self.run_state(*args)
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout)

    def test_missing_previous_contexts_keep_empty_checkset_pending(self):
        previous = {"checks": {"meaningful": ["ci/test"]},
                    "feedback": {"seen_keys": [], "handled_keys": []}}
        state = self.write_json(self.work, "previous.json", previous)
        self.respond(self.api_responses({"statuses": []}, {"check_runs": []}))
        data = self.snapshot(state)
        self.assertEqual(data["ci"], "pending")
        self.assertEqual(data["checks"]["expected_missing"], ["ci/test"])

    def test_required_context_missing_keeps_empty_checkset_pending(self):
        self.process_environment["PR_LOOP_CHECK_REQUIRE"] = "^aggregate$"
        self.respond(self.api_responses({"statuses": []}, {"check_runs": []}))
        data = self.snapshot()
        self.assertEqual(data["ci"], "pending")
        self.assertTrue(data["checks"]["required_missing"])

    def test_empty_checkset_without_expectations_remains_none(self):
        self.respond(self.api_responses({"statuses": []}, {"check_runs": []}))
        data = self.snapshot()
        self.assertEqual(data["ci"], "none")
        self.assertEqual(data["checks"]["expected_missing"], [])
        self.assertFalse(data["checks"]["required_missing"])
