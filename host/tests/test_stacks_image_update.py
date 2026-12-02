import os
from pathlib import Path
import subprocess
import tempfile
import unittest


class StacksImageUpdateTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.stacks = self.root / "stacks"
        self.stacks.mkdir()
        stub = self.root / "docker"
        stub.write_text('''#!/bin/sh
printf '%s %s\\n' "$PWD" "$*" >> "$TEST_COMMANDS"
printf 'PI_VERSION=%s\\n' "${PI_VERSION-unset}" >> "$TEST_DOCKER_ENV"
if [ "$PWD" = "$FAIL_DIR" ] && [ "$*" = "$FAIL_COMMAND" ]
then
    exit 1
fi
exit 0
''')
        stub.chmod(0o755)
        curl = self.root / "curl"
        curl.write_text('''#!/bin/sh
printf '%s\\n' "$*" >> "$TEST_CURL"
if [ -n "$CURL_FAIL" ]
then
    exit 22
fi
printf '%s\\n' "$NPM_LATEST_JSON"
''')
        curl.chmod(0o755)
        self.commands = self.root / "commands"
        self.docker_env = self.root / "docker-env"
        self.curl_calls = self.root / "curl-calls"
        self.env = dict(
            os.environ,
            PATH=f"{self.root}:{os.environ['PATH']}",
            LC_ALL="C",
            TEST_COMMANDS=str(self.commands),
            TEST_DOCKER_ENV=str(self.docker_env),
            TEST_CURL=str(self.curl_calls),
            NPM_LATEST_JSON='{"name": "x", "version": "1.7.0"}',
            CURL_FAIL="",
            FAIL_DIR="",
            FAIL_COMMAND="",
        )
        self.script = str(Path(__file__).resolve().parents[1] / "stacks-image-update.sh")

    def add_stack(self, name):
        stack = self.stacks / name
        stack.mkdir()
        (stack / "compose.yaml").write_text("services: {}\n")
        return stack

    def run_worker(self, fail_dir="", fail_command="", **env):
        return subprocess.run(
            ["bash", self.script, str(self.stacks)],
            env=dict(self.env, FAIL_DIR=fail_dir, FAIL_COMMAND=fail_command, **env),
            text=True,
            capture_output=True,
        )

    def recorded(self):
        if not self.commands.exists():
            return []
        return self.commands.read_text().splitlines()

    def test_local_and_registry_stacks_pull_without_registry_local_images(self):
        registry = self.add_stack("dozzle")
        local = self.add_stack("hermes")
        (self.stacks / "host").mkdir()

        result = self.run_worker()

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        commands = self.recorded()
        expected = []
        for stack in (registry, local):
            expected.extend([
                f"{stack} compose build --pull",
                f"{stack} compose pull --ignore-buildable",
                f"{stack} compose up -d",
            ])
        self.assertEqual(commands, expected)
        self.assertNotIn("--force-recreate", "\n".join(commands))
        self.assertNotIn(" compose pull\n", "\n".join(commands) + "\n")

    def test_job_finder_is_not_built_pulled_or_started_by_the_timer(self):
        self.add_stack("job-finder")
        registry = self.add_stack("dozzle")

        result = self.run_worker()

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.recorded(), [
            f"{registry} compose build --pull",
            f"{registry} compose pull --ignore-buildable",
            f"{registry} compose up -d",
        ])

    def test_build_failure_skips_up_and_continues(self):
        broken = self.add_stack("restricted-mail")
        healthy = self.add_stack("set-brainz")

        result = self.run_worker(str(broken), "compose build --pull")

        self.assertNotEqual(result.returncode, 0)
        commands = self.recorded()
        self.assertEqual(commands[0], f"{broken} compose build --pull")
        self.assertNotIn(f"{broken} compose up -d", commands)
        self.assertEqual(commands[-3:], [
            f"{healthy} compose build --pull",
            f"{healthy} compose pull --ignore-buildable",
            f"{healthy} compose up -d",
        ])

    def test_registry_pull_failure_skips_up(self):
        stack = self.add_stack("sabnzbd")

        result = self.run_worker(str(stack), "compose pull --ignore-buildable")

        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.recorded(), [
            f"{stack} compose build --pull",
            f"{stack} compose pull --ignore-buildable",
        ])

    def docker_pi_versions(self):
        return set(self.docker_env.read_text().splitlines())

    def test_pi_version_is_resolved_once_and_passed_to_every_compose_command(self):
        self.add_stack("dozzle")
        self.add_stack("local-llm-sandboxed")

        result = self.run_worker()

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.curl_calls.read_text().splitlines(), [
            "-fsS --max-time 30 https://registry.npmjs.org/@earendil-works/pi-coding-agent/latest",
        ])
        self.assertEqual(self.docker_pi_versions(), {"PI_VERSION=1.7.0"})
        self.assertIn("PI_VERSION=1.7.0", result.stdout)

    def test_pi_version_lookup_failure_still_updates_stacks_but_fails_the_run(self):
        stack = self.add_stack("local-llm-sandboxed")

        result = self.run_worker(CURL_FAIL="1", PI_VERSION="stale")

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("cannot resolve", result.stdout)
        self.assertEqual(self.recorded(), [
            f"{stack} compose build --pull",
            f"{stack} compose pull --ignore-buildable",
            f"{stack} compose up -d",
        ])
        self.assertEqual(self.docker_pi_versions(), {"PI_VERSION=unset"})

    def test_unexpected_pi_version_text_is_rejected(self):
        self.add_stack("local-llm-sandboxed")

        result = self.run_worker(NPM_LATEST_JSON='{"version": "1.7.0; rm -rf /"}')

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("cannot resolve", result.stdout)
        self.assertEqual(self.docker_pi_versions(), {"PI_VERSION=unset"})

    def test_missing_compose_file_is_an_error(self):
        result = self.run_worker()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("no compose.yaml", result.stdout)
        self.assertEqual(self.recorded(), [])


if __name__ == "__main__":
    unittest.main()
