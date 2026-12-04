"""Contracts for the local llama.cpp provider in the AI sidebar."""

from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[3]
SERVICE = (ROOT / "services/ai/LlamaCppCatalog.qml").read_text(encoding="utf-8")
AI = (ROOT / "services/Ai.qml").read_text(encoding="utf-8")
CATALOG = (ROOT / "services/ai/ModelCatalog.qml").read_text(encoding="utf-8")
PAGE = (ROOT / "services/ai/blocks/AiLlamaCppModelsPage.qml").read_text(encoding="utf-8")
PICKER = (ROOT / "services/ai/blocks/AiModelPickerPopover.qml").read_text(encoding="utf-8")
CONTROL_BAR = (ROOT / "modules/ii/sidebarPolicies/aiChat/ChatControlBar.qml").read_text(encoding="utf-8")
AI_INDEX = (ROOT / "scripts/ai/ai_index.py").read_text(encoding="utf-8")


class LlamaCppCatalogTests(unittest.TestCase):
    def test_service_is_a_quickshell_singleton(self):
        self.assertIn("pragma Singleton", SERVICE)
        self.assertIn("\nimport Quickshell\n", SERVICE)

    def test_service_discovers_models_from_props(self):
        self.assertIn('root.defaultEndpoint + "/props"', SERVICE)
        self.assertIn("function refreshRunningModels()", SERVICE)
        self.assertIn("function setRunningModels(payload)", SERVICE)
        self.assertIn("model_path", SERVICE)
        self.assertIn("model_alias", SERVICE)
        self.assertIn("n_ctx", SERVICE)

    def test_service_curates_local_gguf_families(self):
        self.assertIn("readonly property var models", SERVICE)
        self.assertIn('provider: Translation.tr("llama.cpp")', SERVICE)
        self.assertIn("function normalizeModelName(modelName): string", SERVICE)

    def test_service_does_not_pull_models(self):
        # llama-server does not manage a library; downloads are out of scope.
        self.assertNotIn("curl", SERVICE)
        self.assertNotIn("/api/pull", SERVICE)


class LlamaCppProviderTests(unittest.TestCase):
    def test_provider_is_registered_in_the_catalog(self):
        self.assertIn('id: "llamacpp"', CATALOG)
        self.assertIn('name: "llama.cpp"', CATALOG)
        self.assertIn("http://127.0.0.1:8080/v1/chat/completions", CATALOG)
        self.assertIn("requires_key: false", CATALOG)

    def test_running_models_feed_the_provider(self):
        self.assertIn("llamaCppRunningModels", CATALOG)
        self.assertIn("llamaCppEntries", CATALOG)
        self.assertIn("llamaCppRunningModels: root.llamaCppRunningModels", AI)

    def test_ai_syncs_running_models_and_refreshes_the_index(self):
        self.assertIn("function syncLlamaCppModels()", AI)
        self.assertIn("function refreshLlamaCppModels()", AI)
        self.assertIn("llamacpp_models", AI)


class LlamaCppPageTests(unittest.TestCase):
    def test_page_lists_running_and_curated_models(self):
        self.assertIn("LlamaCppCatalog.runningModels", PAGE)
        self.assertIn("LlamaCppCatalog.models", PAGE)
        self.assertIn("Translation.tr(\"Running\")", PAGE)

    def test_page_picks_a_running_model(self):
        self.assertIn("function useModel(modelName: string)", PAGE)
        self.assertIn('Ai.setModel("llamacpp:" + name, false)', PAGE)
        self.assertIn('provider: "llamacpp"', PAGE)

    def test_page_refreshes_on_open(self):
        self.assertIn("LlamaCppCatalog.refreshRunningModels()", PAGE)


class LlamaCppUiTests(unittest.TestCase):
    def test_picker_hosts_the_llama_cpp_page(self):
        self.assertIn("llamaCppModelsOpen", PICKER)
        self.assertIn("llamacpp-catalog", PICKER)
        self.assertIn("root.llamaCppModelsOpen = true", PICKER)
        self.assertIn("AiLlamaCppModelsPage", PICKER)

    def test_picker_keeps_the_provider_visible_without_models(self):
        self.assertIn('providerIds[i] === "llamacpp"', PICKER)

    def test_control_bar_opens_the_page(self):
        self.assertIn("llamaCppModels", CONTROL_BAR)
        self.assertIn("AiLlamaCppModelsPage", CONTROL_BAR)


class AiIndexTests(unittest.TestCase):
    def test_index_discovers_loaded_models(self):
        self.assertIn("def list_llamacpp_models()", AI_INDEX)
        self.assertIn('"llamacpp_models"', AI_INDEX)
        self.assertIn("127.0.0.1:8080/props", AI_INDEX)
        self.assertIn("default_generation_settings", AI_INDEX)


if __name__ == "__main__":
    unittest.main()