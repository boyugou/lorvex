import unittest

from intent_runtime import APP_INTENT, missing_runtime_actions


class RuntimeActionsTests(unittest.TestCase):
    def test_only_a_compiled_app_intent_conformance_satisfies_the_catalog(self):
        catalog = {name: {"fullyQualifiedTypeName": f"Calendar.{name}"}
                   for name in ("ReadDay", "MoveDay")}
        records = (f"protocol conformance[0]: type: ReadDay, protocol: {APP_INTENT}, flags: 0\n"
                   "protocol conformance[1]: type: MoveDay, protocol: AppEntity, flags: 0\n")
        self.assertEqual(missing_runtime_actions(catalog, records), ["MoveDay"])
