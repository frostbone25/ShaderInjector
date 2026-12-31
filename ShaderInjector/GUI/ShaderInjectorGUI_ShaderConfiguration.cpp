//ShaderInjectorGUI.cpp
#include "ShaderInjectorGUI.h"

#include <algorithm>
#include <cstdio>
#include <cstdint>
#include <cstdlib>
#include <map>
#include <string>
#include <mutex>
#include <set>
#include <unordered_map>
#include <vector>

//3RD Party
#include "imgui.h"

//custom
#include "HookD3D12.h"
#include "IO/ShaderInjectorIO.h"
#include "Hash/Hash.h"
#include "Globals.h"
#include "ModifiedShader/DatabaseModifiedShaders.h"
#include "RenderPass/DatabaseRenderPasses.h"
#include "RenderPass/RenderPassShaderCompileQueue.h"
#include "ShaderConfiguration/DatabaseShaderConfigurations.h"
#include "ShaderConfiguration/ConfigurationProgress.h"
#include "ShaderConfiguration/ConfigurationProgressTask.h"
#include "ModifiedShader/ModifiedShaderCreation.h"
#include "RenderDoc/RenderDocIntegration.h"
#include "RenderPass/RenderPassRuntime.h"
#include "RenderPass/RenderPassConfigurationProperties.h"
#include "ShaderResource/ShaderResource.h"
#include "ShaderDiscovery/ShaderAutomaticDiscovery.h"
#include "StringHelper.h"
#include "GUI/ShaderInjectorGUITooltips.h"
#include "Input/Keycodes.h"
#include "ShaderInjectorVersion.h"

namespace ShaderInjectorGUI
{
	static char gShaderConfigurationSearch[256]{};
	static char gPresetName[256]{};
	static char gCategoryName[128]{};
	static char gRenderPassPropertyName[128]{};
	static char gRenderPassPropertyDescription[2048]{};
	static char gRenderPassPropertyDefaultValue[32] = "true";
	static char gConfigurationManagementMessage[512]{};
	static char gSelectedPropertyName[128]{};
	static char gSelectedPropertyDescription[2048]{};
	static char gConfigurationEnumType[128]{};
	static char gConfigurationEnumName[128]{};
	static bool gShaderConfigurationDirty = false;
	static bool gShaderConfigurationNeedsApply = false;
	static bool gDeletePresetConfirmationOpen = false;
	static std::string gPresetIDPendingDelete;
	static bool gCreatePresetConfirmationOpen = false;
	static std::string gPresetIDPendingCreate;
	static std::string gSelectedShaderConfigurationPropertyID;
	static std::string gEditingShaderConfigurationPropertyID;
	static double gShaderConfigurationFinishedTime = -1.0;

	bool ShaderConfigurationOperationIsRunning()
	{
		const auto progress = DatabaseShaderConfigurations::GetOperationProgressTracker();

		return progress && progress->GetSnapshot().blocksEditing;
	}

	bool CancelBackgroundCompilationForEdit()
	{
		const auto progress = DatabaseShaderConfigurations::GetOperationProgressTracker();

		if (!progress)
			return true;

		const ShaderConfiguration::ConfigurationProgressSnapshot snapshot = progress->GetSnapshot();

		if (snapshot.finished || snapshot.cancellationRequested)
			return true;

		if (snapshot.blocksEditing)
			return false;

		const bool canceled = DatabaseShaderConfigurations::CancelBackgroundCompilation();

		if (canceled)
			gShaderConfigurationFinishedTime = -1.0;

		return canceled;
	}

	void MarkShaderConfigurationEdited(bool markDirty = true, bool needsApply = true)
	{
		CancelBackgroundCompilationForEdit();
		gShaderConfigurationFinishedTime = -1.0;

		if (markDirty)
			gShaderConfigurationDirty = true;

		if (needsApply)
			gShaderConfigurationNeedsApply = true;
	}

	void ProcessShaderConfigurationOperation()
	{
		const auto operationResult = DatabaseShaderConfigurations::ProcessCompletedOperation();

		if (!operationResult.completed)
			return;

		if (!operationResult.succeeded)
		{
			WriteToRuntimeLogError("Shader Configuration operation failed: " + operationResult.errorMessage);
			return;
		}

		gShaderConfigurationDirty = false;
		const auto progress = DatabaseShaderConfigurations::GetOperationProgressTracker();

		if (operationResult.applying)
		{
			gShaderConfigurationNeedsApply = false;
			DatabaseRenderPasses::PublishRuntimeConfiguration(true);

			//keep this operation open until its shaders have been compiled and published.
			progress->BeginCompiling();
			const bool includeInactivePackages = operationResult.forceRecompileAll;
			std::shared_ptr<const ShaderConfiguration::CompileConfiguration> previousConfiguration = operationResult.previousConfiguration;

			if (operationResult.forceRecompileAll)
				previousConfiguration.reset();

			//the pass queue applies its own dependency filter and owns its target-variant compilation.
			const auto modifiedShaderResult = RecompileModifiedShaders(includeInactivePackages, previousConfiguration, false);
			const auto renderPassResult = DatabaseRenderPasses::QueueAllRenderPassShaderCompiles(previousConfiguration);
			const size_t failedRequests = static_cast<size_t>(modifiedShaderResult.failedPackageCount) + renderPassResult.failedRenderPassCount;

			//a rejected request still counts as finished work, with a visible failure.
			for (size_t failureIndex = 0; failureIndex < failedRequests; ++failureIndex)
			{
				const auto failedTask = progress->BeginTask();
				failedTask->MarkFailed();
			}

			for (const std::string& error : renderPassResult.errors)
				WriteToRuntimeLogError(error);

			WriteToRuntimeLogSuccess("Applied Shader Configuration properties=" + std::to_string(operationResult.applyResult.propertyCount));
		}
		else
			WriteToRuntimeLogSuccess("Reloaded Shader Configuration properties.");

		//render-pass jobs can add their target variants before their own task finishes.
		progress->FinishDispatch();
	}

	void DrawShaderConfigurationProgress()
	{
		const auto tracker = DatabaseShaderConfigurations::GetOperationProgressTracker();

		if (!tracker)
			return;

		const auto progress = tracker->GetSnapshot();
		float fraction = 0.0f;

		if (progress.total > 0)
			fraction = static_cast<float>(progress.completed) / static_cast<float>(progress.total);

		std::string overlay = progress.stage;
		const bool priorityComplete = progress.dispatchFinished && !progress.cancellationRequested && progress.priorityTotal > 0 &&
			progress.priorityCompleted >= progress.priorityTotal &&
			progress.priorityFailed == 0;
		const size_t displayedPriorityCompleted = (std::min)(progress.priorityCompleted, progress.priorityTotal);

		if (priorityComplete && !progress.finished)
			overlay = "Active shaders ready; compiling remaining shaders " + std::to_string(progress.completed) + "/" + std::to_string(progress.total);
		else if (progress.dispatchFinished && progress.priorityTotal > 0 && !progress.finished)
			overlay = "Compiling active shaders " + std::to_string(displayedPriorityCompleted) + "/" + std::to_string(progress.priorityTotal) +
				" (" + std::to_string(progress.completed) + "/" + std::to_string(progress.total) + " total)";

		if (progress.total > 0 && progress.priorityTotal == 0)
			overlay += " " + std::to_string(progress.completed) + "/" + std::to_string(progress.total);

		if (progress.cancellationRequested)
		{
			if (gShaderConfigurationFinishedTime < 0.0)
				gShaderConfigurationFinishedTime = ImGui::GetTime();

			if (ImGui::GetTime() - gShaderConfigurationFinishedTime > 3.0)
				return;

			fraction = 1.0f;
			overlay = "Background compilation canceled; apply changes to restart";
		}
		else if (progress.finished)
		{
			if (gShaderConfigurationFinishedTime < 0.0)
				gShaderConfigurationFinishedTime = ImGui::GetTime();

			if (ImGui::GetTime() - gShaderConfigurationFinishedTime > 3.0)
				return;

			fraction = 1.0f;
			overlay = "Shader Configuration complete";

			if (progress.failed > 0 || !progress.errorMessage.empty())
				overlay = "Shader Configuration finished with errors";
		}
		else
			gShaderConfigurationFinishedTime = -1.0;

		if (progress.failed > 0)
			overlay += " (" + std::to_string(progress.failed) + " failed)";

		if (progress.canceled > 0)
			overlay += " (" + std::to_string(progress.canceled) + " superseded)";

		//scope the completed fill color to this bar so other progress bars keep their theme.
		const bool progressIsGreen = priorityComplete;

		if (progressIsGreen)
			ImGui::PushStyleColor(ImGuiCol_PlotHistogram, ImVec4(0.2f, 0.7f, 0.3f, 1.0f));

		ImGui::ProgressBar(fraction, ImVec2(-FLT_MIN, 0), overlay.c_str());

		if (progressIsGreen)
			ImGui::PopStyleColor();

		if (ImGui::IsItemHovered())
		{
			if (!progress.errorMessage.empty())
				ImGui::SetTooltip("%s", progress.errorMessage.c_str());
			else
				ImGui::SetTooltip("Progress includes saving settings, compiling shaders, and loading their replacements. Current shaders remain active while their replacements are prepared.");
		}
	}

	bool ShaderConfigurationPropertyMatchesSearch(const ShaderConfiguration::PropertyDisk& property, const std::string& lowercaseSearch)
	{
		if (lowercaseSearch.empty())
			return true;

		const std::string searchableText = StringHelper::LowercaseAscii(
			property.name + "\n" +
			property.sourceFile + "\n" +
			property.sourcePath + "\n" +
			property.description + "\n" +
			property.category + "\n" +
			property.enumType);

		if (searchableText.find(lowercaseSearch) != std::string::npos)
			return true;

		if (!property.IsEnumOption())
			return false;

		std::string optionWords = StringHelper::LowercaseAscii(property.name);
		std::replace(optionWords.begin(), optionWords.end(), '_', ' ');
		return optionWords.find(lowercaseSearch) != std::string::npos;
	}

	//category names in display order, and where to find each one.
	struct CategoryList
	{
		std::vector<std::string> documentNames;
		std::vector<std::string> names;
		std::unordered_map<std::string, size_t> indices;
	};

	//sorting the names was the menu's largest cost, so keep the sorted list until a name in the document changes.
	const CategoryList& GetShaderConfigurationCategories(const ShaderConfiguration::DocumentDisk& document)
	{
		static CategoryList list;
		const bool unchanged = !list.names.empty() &&
			std::equal(list.documentNames.begin(), list.documentNames.end(), document.categories.begin(), document.categories.end(), [](const std::string& name, const ShaderConfiguration::ShaderConfigurationCategory& category)
			{
				return name == category.name;
			});

		if (unchanged)
			return list;

		list = {};
		std::vector<std::pair<std::string, std::string>> sortedNames{ {"uncategorized", "Uncategorized"} };

		for (const ShaderConfiguration::ShaderConfigurationCategory& category : document.categories)
		{
			list.documentNames.push_back(category.name);

			if (category.name != "Uncategorized")
				sortedNames.emplace_back(StringHelper::LowercaseAscii(category.name), category.name);
		}

		//keep category groups and their selectors in the same alphabetical order.
		std::stable_sort(sortedNames.begin(), sortedNames.end(), [](const auto& firstCategory, const auto& secondCategory)
		{
			return firstCategory.first < secondCategory.first;
		});

		for (const auto& category : sortedNames)
		{
			list.indices.emplace(category.second, list.names.size());
			list.names.push_back(category.second);
		}

		return list;
	}

	std::vector<std::string> ShaderConfigurationCategoryNames(const ShaderConfiguration::DocumentDisk& document)
	{
		return GetShaderConfigurationCategories(document).names;
	}

	std::string GetShaderConfigurationCategoryDescription(const ShaderConfiguration::DocumentDisk& document, const std::string& categoryName)
	{
		for (const ShaderConfiguration::ShaderConfigurationCategory& category : document.categories)
		{
			if (category.name == categoryName)
				return category.description;
		}

		return {};
	}

	void SetConfigurationManagementMessage(const std::string& message);

	void DrawShaderConfigurationCategorySelector(ShaderConfiguration::PropertyDisk& property, const std::vector<std::string>& categories)
	{
		PropertyWidgets::PrepareRow("Category");

		if (ImGui::BeginCombo("##PropertyCategory", property.category.c_str()))
		{
			for (const std::string& category : categories)
			{
				const bool selected = property.category == category;

				if (ImGui::Selectable(category.c_str(), selected))
				{
					if (selected)
						continue;

					std::string error;

					if (DatabaseShaderConfigurations::SetPropertyCategory(property.id, category, error))
					{
						MarkShaderConfigurationEdited(false, false);
						SetConfigurationManagementMessage("");
					}
					else
						SetConfigurationManagementMessage(error);

					//a failed metadata save can replace the property storage during rollback.
					break;
				}

				if (selected)
					ImGui::SetItemDefaultFocus();
			}

			ImGui::EndCombo();
		}
	}

	void SetConfigurationManagementMessage(const std::string& message)
	{
		std::snprintf(gConfigurationManagementMessage, sizeof(gConfigurationManagementMessage), "%s", message.c_str());
	}

	bool ApplyShaderConfigurationPropertyChanges(bool forceRecompileAll = false)
	{
		std::string validationError;

		if (!RenderPass::ValidateConfigurationProperties(DatabaseShaderConfigurations::GetEditableDocument(), DatabaseRenderPasses::GetRenderPasses(), validationError))
		{
			SetConfigurationManagementMessage(validationError);
			return false;
		}

		if (!DatabaseShaderConfigurations::QueueApplyChanges(forceRecompileAll))
			return false;

		gShaderConfigurationFinishedTime = -1.0;
		SetConfigurationManagementMessage("");
		return true;
	}

	bool SelectShaderConfigurationPreset(const std::string& presetID)
	{
		if (gShaderConfigurationDirty)
		{
			SetConfigurationManagementMessage("Save the current preset before switching presets.");
			return false;
		}

		if (DatabaseShaderConfigurations::GetEditableDocument().presetID == presetID)
			return true;

		if (!CancelBackgroundCompilationForEdit())
			return false;

		std::string error;

		if (!DatabaseShaderConfigurations::SelectPreset(presetID, error))
		{
			SetConfigurationManagementMessage(error);
			return false;
		}

		//preset selection uses the same validation, background apply, and progress as the button.
		MarkShaderConfigurationEdited(false, true);
		return ApplyShaderConfigurationPropertyChanges();
	}

	//marks the preset the injector starts with when ShaderInjector.ini has no other choice.
	std::string GetPresetDisplayName(const ShaderConfiguration::PresetDisk& preset, const std::string& injectorDefaultPresetID)
	{
		if (preset.id == injectorDefaultPresetID)
			return preset.name + " (Injector default)";
		return preset.name;
	}

	std::string GetShaderConfigurationPresetName(const ShaderConfiguration::DocumentDisk& document)
	{
		const std::string injectorDefaultPresetID = DatabaseShaderConfigurations::GetInjectorDefaultPresetID();
		for (const ShaderConfiguration::PresetDisk& preset : DatabaseShaderConfigurations::GetPresets())
		{
			if (preset.id == document.presetID)
				return GetPresetDisplayName(preset, injectorDefaultPresetID);
		}

		return "Unknown preset";
	}

	//appends " (New)" to the source preset's name, again while another preset already uses the result,
	//because SelectedPreset in ShaderInjector.ini identifies presets by name.
	std::string GetNewShaderConfigurationPresetName(const std::string& sourcePresetName)
	{
		const std::vector<ShaderConfiguration::PresetDisk>& presets = DatabaseShaderConfigurations::GetPresets();
		std::string name = sourcePresetName;

		do
			name += " (New)";
		while (std::any_of(presets.begin(), presets.end(), [&name](const ShaderConfiguration::PresetDisk& preset) { return preset.name == name; }));

		return name;
	}

	void DrawShaderConfigurationDescriptionTooltip(const std::string& description)
	{
		if (!description.empty() && ImGui::BeginItemTooltip())
		{
			ImGui::PushTextWrapPos(ImGui::GetFontSize() * 32.0f);
			ImGui::TextUnformatted(description.c_str());
			ImGui::PopTextWrapPos();
			ImGui::EndTooltip();
		}
	}

	void DrawShaderConfigurationDescriptionInput(const char* helpText, std::string& descriptionDraft)
	{
		const float descriptionHeight = ImGui::GetTextLineHeight() * 7.0f + ImGui::GetStyle().FramePadding.y * 2.0f;
		PropertyWidgets::PrepareRow("Description", helpText, descriptionHeight);

		//let imgui grow the draft as needed so existing descriptions remain fully editable.
		const auto resizeDescription = [](ImGuiInputTextCallbackData* callbackData)
		{
			auto& draft = *static_cast<std::string*>(callbackData->UserData);
			draft.resize(callbackData->BufTextLen);
			callbackData->Buf = draft.data();
			return 0;
		};
		//wrap within the value column and let imgui show its vertical scrollbar when the text overflows.
		const ImGuiInputTextFlags descriptionFlags = ImGuiInputTextFlags_CallbackResize | ImGuiInputTextFlags_WordWrap;
		ImGui::InputTextMultiline("##Description", descriptionDraft.data(), descriptionDraft.capacity() + 1, ImVec2(ImGui::CalcItemWidth(), descriptionHeight), descriptionFlags, resizeDescription, &descriptionDraft);
	}

	void DrawShaderConfigurationManagement(ShaderConfiguration::DocumentDisk& document)
	{
		static std::string editingPresetID;
		static std::string savedPresetDescription;
		static std::string presetDescriptionDraft;
		static std::string namedPresetID;
		static std::string namedPresetName;

		const bool operationRunning = ShaderConfigurationOperationIsRunning();
		const std::vector<ShaderConfiguration::PresetDisk>& presets = DatabaseShaderConfigurations::GetPresets();
		const std::string activePresetName = GetShaderConfigurationPresetName(document);
		const std::string injectorDefaultPresetID = DatabaseShaderConfigurations::GetInjectorDefaultPresetID();
		const auto getActiveDescription = [&document, &presets]() -> std::string
		{
			for (const ShaderConfiguration::PresetDisk& preset : presets)
			{
				if (preset.id == document.presetID)
					return preset.description;
			}
			return {};
		};

		ImGui::BeginDisabled(operationRunning);
		PropertyWidgets::PrepareRow("Active preset");
		const float activePresetWidth = ImGui::GetContentRegionAvail().x;
		const float savePresetWidth = ImGui::CalcTextSize("Save Preset").x + ImGui::GetStyle().FramePadding.x * 2.0f;
		ImGui::SetNextItemWidth((std::max)(1.0f, activePresetWidth - savePresetWidth - ImGui::GetStyle().ItemSpacing.x));

		if (ImGui::BeginCombo("##ActivePresetShaderConfiguration", activePresetName.c_str()))
		{
			for (const ShaderConfiguration::PresetDisk& preset : presets)
			{
				const bool selected = preset.id == document.presetID;

				//the id suffix keeps the item stable when the default marker moves between presets.
				const std::string presetLabel = GetPresetDisplayName(preset, injectorDefaultPresetID) + "##" + preset.id;
				if (ImGui::Selectable(presetLabel.c_str(), selected) && !selected)
					SelectShaderConfigurationPreset(preset.id);

				DrawShaderConfigurationDescriptionTooltip(preset.description);

				if (selected)
					ImGui::SetItemDefaultFocus();
			}

			ImGui::EndCombo();
		}
		else
			DrawShaderConfigurationDescriptionTooltip(getActiveDescription());

		ImGui::SameLine();
		ImGui::BeginDisabled(operationRunning || !gShaderConfigurationDirty);
		if (ImGui::Button("Save Preset##ShaderConfiguration"))
		{
			std::string error;
			if (DatabaseShaderConfigurations::SavePreset(error))
			{
				gShaderConfigurationDirty = false;
				SetConfigurationManagementMessage("Preset saved.");
			}
			else
				SetConfigurationManagementMessage(error);
		}
		ImGui::EndDisabled();

		if (ImGui::TreeNode("Preset##ShaderConfiguration"))
		{
			std::string storedPresetName;

			for (const ShaderConfiguration::PresetDisk& preset : presets)
			{
				if (preset.id == document.presetID)
					storedPresetName = preset.name;
			}

			//refill only when the node opens or the active preset changes, so typing is left alone.
			if (ImGui::IsItemToggledOpen() || namedPresetID != document.presetID || namedPresetName != storedPresetName)
			{
				namedPresetID = document.presetID;
				namedPresetName = storedPresetName;
				std::snprintf(gPresetName, sizeof(gPresetName), "%s", storedPresetName.c_str());
			}

			PropertyWidgets::PrepareRow("Preset name");
			ImGui::InputTextWithHint("##PresetName", "Name for rename", gPresetName, sizeof(gPresetName));
			const std::string activeDescription = getActiveDescription();

			//keep the draft tied to the preset whose text was loaded this frame.
			if (editingPresetID != document.presetID || savedPresetDescription != activeDescription)
			{
				editingPresetID = document.presetID;
				savedPresetDescription = activeDescription;
				presetDescriptionDraft = activeDescription;
			}

			ImGui::PushID(editingPresetID.c_str());
			DrawShaderConfigurationDescriptionInput("This text is saved in the preset and appears when you hover over it.", presetDescriptionDraft);
			ImGui::PopID();

			ImGui::BeginDisabled(gShaderConfigurationDirty);

			if (ImGui::Button("Create New##ShaderConfigurationPreset"))
			{
				gPresetIDPendingCreate = document.presetID;
				gCreatePresetConfirmationOpen = true;
			}

			ImGui::SameLine();

			if (ImGui::Button("Rename##ShaderConfigurationPreset"))
			{
				std::string error;

				if (DatabaseShaderConfigurations::RenamePreset(document.presetID, gPresetName, error))
				{
					//show the stored form of the new name, which has surrounding spaces trimmed.
					namedPresetID.clear();
					SetConfigurationManagementMessage("");
				}
				else
					SetConfigurationManagementMessage(error);
			}

			ImGui::EndDisabled();
			ImGui::SameLine();

			ImGui::BeginDisabled(editingPresetID != document.presetID || presetDescriptionDraft == savedPresetDescription);
			if (ImGui::Button("Save Description##ShaderConfigurationPreset"))
			{
				std::string error;
				if (DatabaseShaderConfigurations::SetPresetDescription(editingPresetID, presetDescriptionDraft, error))
				{
					savedPresetDescription = presetDescriptionDraft;
					SetConfigurationManagementMessage("");
				}
				else
					SetConfigurationManagementMessage(error);
			}

			ImGui::EndDisabled();

			ImGui::SameLine();

			if (ImGui::Button("Open Folder##ShaderConfigurationPresets") && !ShaderInjectorIO::OpenDirectory(ShaderInjectorIO::GetShaderConfigurationDirectory()))
				WriteToRuntimeLogError("Could not open the Shader Configuration folder.");

			ImGui::SameLine();
			ImGui::BeginDisabled(gShaderConfigurationDirty);
			if (ImGui::Button("Delete Preset##ShaderConfigurationPreset"))
			{
				gPresetIDPendingDelete = document.presetID;
				gDeletePresetConfirmationOpen = true;
			}
			ImGui::EndDisabled();

			ImGui::BeginDisabled(document.presetID == injectorDefaultPresetID);
			if (ImGui::Button("Set as Injector Default##ShaderConfigurationPreset"))
			{
				std::string error;
				if (DatabaseShaderConfigurations::SetInjectorDefaultPreset(document.presetID, error))
					SetConfigurationManagementMessage("Injector default preset set to " + activePresetName + ".");
				else
					SetConfigurationManagementMessage(error);
			}
			ImGui::EndDisabled();
			if (ImGui::IsItemHovered(ImGuiHoveredFlags_AllowWhenDisabled))
				ImGui::SetTooltip("Used when ShaderInjector.ini is missing or its [ShaderConfiguration] SelectedPreset is Default. Saved in the configuration catalog.");
			ImGui::TreePop();
		}

		if (ImGui::BeginPopupModal("Create New Shader Configuration Preset?", nullptr, ImGuiWindowFlags_AlwaysAutoResize))
		{
			ImGui::TextWrapped("Create a new preset from the current preset's settings?");

			if (ImGui::Button("Create New##ConfirmCreatePreset"))
			{
				std::string sourcePresetName;

				for (const ShaderConfiguration::PresetDisk& preset : presets)
				{
					if (preset.id == gPresetIDPendingCreate)
						sourcePresetName = preset.name;
				}

				std::string error;

				if (DatabaseShaderConfigurations::CreatePreset(GetNewShaderConfigurationPresetName(sourcePresetName), error))
				{
					MarkShaderConfigurationEdited(false, true);
					gShaderConfigurationDirty = false;
					SetConfigurationManagementMessage("");
				}
				else
					SetConfigurationManagementMessage(error);

				gCreatePresetConfirmationOpen = false;
				ImGui::CloseCurrentPopup();
			}

			ImGui::SameLine();

			if (ImGui::Button("Cancel##CreatePreset"))
			{
				gCreatePresetConfirmationOpen = false;
				ImGui::CloseCurrentPopup();
			}

			ImGui::EndPopup();
		}

		if (gCreatePresetConfirmationOpen)
			ImGui::OpenPopup("Create New Shader Configuration Preset?");

		if (ImGui::BeginPopupModal("Delete Shader Configuration Preset?", nullptr, ImGuiWindowFlags_AlwaysAutoResize))
		{
			ImGui::TextWrapped("Delete this preset and its saved values?");

			if (ImGui::Button("Delete Preset"))
			{
				std::string error;

				if (DatabaseShaderConfigurations::DeletePreset(gPresetIDPendingDelete, error))
				{
					MarkShaderConfigurationEdited(false, true);
					gShaderConfigurationDirty = false;
					SetConfigurationManagementMessage("");
				}
				else
					SetConfigurationManagementMessage(error);

				gDeletePresetConfirmationOpen = false;
				ImGui::CloseCurrentPopup();
			}

			ImGui::SameLine();

			if (ImGui::Button("Cancel##DeletePreset"))
			{
				gDeletePresetConfirmationOpen = false;
				ImGui::CloseCurrentPopup();
			}

			ImGui::EndPopup();
		}

		if (gDeletePresetConfirmationOpen)
			ImGui::OpenPopup("Delete Shader Configuration Preset?");

		ImGui::EndDisabled();
		if (gConfigurationManagementMessage[0] != '\0')
			ImGui::TextWrapped("%s", gConfigurationManagementMessage);
	}

	void DrawShaderConfigurationCategories(const ShaderConfiguration::DocumentDisk& document, const std::vector<std::string>& categories)
	{
		static std::string selectedCategoryName = "Uncategorized";
		static std::string editingCategoryName;
		static std::string savedDescription;
		static std::string descriptionDraft;

		const bool operationRunning = ShaderConfigurationOperationIsRunning();
		ImGui::BeginDisabled(operationRunning);

		//track the selection by name because adding or renaming a category can reorder the list.
		if (std::find(categories.begin(), categories.end(), selectedCategoryName) == categories.end())
			selectedCategoryName = "Uncategorized";

		PropertyWidgets::PrepareRow("Recognized category");

		if (ImGui::BeginCombo("##ManageCategory", selectedCategoryName.c_str()))
		{
			for (const std::string& categoryName : categories)
			{
				if (ImGui::Selectable(categoryName.c_str(), selectedCategoryName == categoryName))
				{
					selectedCategoryName = categoryName;
					std::snprintf(gCategoryName, sizeof(gCategoryName), "%s", categoryName.c_str());
				}
			}

			ImGui::EndCombo();
		}

		PropertyWidgets::PrepareRow("Category name");
		ImGui::InputTextWithHint("##NewCategoryName", "Name for add or rename", gCategoryName, sizeof(gCategoryName));

		const std::string currentDescription = GetShaderConfigurationCategoryDescription(document, selectedCategoryName);

		//start from the catalog text when the selection or the saved description changes.
		if (editingCategoryName != selectedCategoryName || savedDescription != currentDescription)
		{
			editingCategoryName = selectedCategoryName;
			savedDescription = currentDescription;
			descriptionDraft = currentDescription;
		}

		ImGui::PushID(selectedCategoryName.c_str());
		DrawShaderConfigurationDescriptionInput("This text appears when you hover over the category in the properties list.", descriptionDraft);
		ImGui::PopID();

		if (ImGui::Button("Add##ShaderConfigurationCategory"))
		{
			std::string error;

			if (DatabaseShaderConfigurations::AddCategory(gCategoryName, error))
			{
				MarkShaderConfigurationEdited(false, false);
				selectedCategoryName = StringHelper::TrimWhitespace(gCategoryName);
				gCategoryName[0] = '\0';
				SetConfigurationManagementMessage("");
			}
			else
				SetConfigurationManagementMessage(error);
		}

		ImGui::SameLine();

		if (ImGui::Button("Rename##ShaderConfigurationCategory"))
		{
			std::string error;

			if (selectedCategoryName == "Uncategorized")
				SetConfigurationManagementMessage("The Uncategorized category cannot be renamed.");
			else if (DatabaseShaderConfigurations::RenameCategory(selectedCategoryName, gCategoryName, error))
			{
				MarkShaderConfigurationEdited(false, false);
				selectedCategoryName = StringHelper::TrimWhitespace(gCategoryName);
				gCategoryName[0] = '\0';
				SetConfigurationManagementMessage("");
			}
			else
				SetConfigurationManagementMessage(error);
		}

		ImGui::SameLine();

		ImGui::BeginDisabled(descriptionDraft == savedDescription);
		if (ImGui::Button("Save Description##ShaderConfigurationCategory"))
		{
			std::string error;
			if (DatabaseShaderConfigurations::SetCategoryDescription(selectedCategoryName, descriptionDraft, error))
			{
				savedDescription = descriptionDraft;
				SetConfigurationManagementMessage("");
			}
			else
				SetConfigurationManagementMessage(error);
		}
		ImGui::EndDisabled();

		ImGui::SameLine();

		if (ImGui::Button("Remove##ShaderConfigurationCategory"))
		{
			std::string error;

			if (DatabaseShaderConfigurations::RemoveCategory(selectedCategoryName, error))
			{
				MarkShaderConfigurationEdited(false, false);
				selectedCategoryName = "Uncategorized";
				gCategoryName[0] = '\0';
				SetConfigurationManagementMessage("");
			}
			else
				SetConfigurationManagementMessage(error);
		}

		ImGui::EndDisabled();
	}

	void DrawShaderConfigurationEnumSetup(const ShaderConfiguration::DocumentDisk& document)
	{
		ImGui::SeparatorText("Shader Enums");
		static std::string selectedType;
		const auto enumTypes = ShaderConfiguration::CollectEnumTypes(document);
		const auto selectType = [&document](const std::string& enumType)
		{
			selectedType = enumType;
			std::snprintf(gConfigurationEnumType, sizeof(gConfigurationEnumType), "%s", enumType.c_str());
			std::snprintf(gConfigurationEnumName, sizeof(gConfigurationEnumName), "%s", ShaderConfiguration::GetEnumName(document, enumType).c_str());
		};

		if (!selectedType.empty() && enumTypes.count(selectedType) == 0)
			selectType({});

		const char* preview = "New Enum Type";

		if (!selectedType.empty())
			preview = selectedType.c_str();

		if (PropertyWidgets::BeginCombo("Recognized Enum Type", "ManageConfigurationEnum", preview))
		{
			if (ImGui::Selectable("New Enum Type##Create", selectedType.empty()))
				selectType({});

			for (const std::string& enumType : enumTypes)
			{
				if (ImGui::Selectable(enumType.c_str(), enumType == selectedType))
					selectType(enumType);
			}

			ImGui::EndCombo();
		}

		PropertyWidgets::PrepareRow("Enum Type");
		ImGui::InputTextWithHint("##ConfigurationEnumType", "Type from [CONFIG ENUM]", gConfigurationEnumType, sizeof(gConfigurationEnumType));
		PropertyWidgets::PrepareRow("Variable Name");
		ImGui::InputTextWithHint("##ConfigurationEnumName", "Dropdown label", gConfigurationEnumName, sizeof(gConfigurationEnumName));

		const std::string enumType = StringHelper::TrimWhitespace(gConfigurationEnumType);
		const std::string variableName = StringHelper::TrimWhitespace(gConfigurationEnumName);

		if (selectedType.empty())
		{
			ImGui::BeginDisabled(enumType.empty() || enumTypes.count(enumType) != 0);

			if (ImGui::Button("Add Enum Type"))
			{
				std::string label = variableName;

				if (label.empty())
					label = enumType;

				std::string error;

				if (DatabaseShaderConfigurations::SetEnumName(enumType, label, error))
					selectType(enumType);

				SetConfigurationManagementMessage(error);
			}

			ImGui::EndDisabled();
			return;
		}

		const std::string savedName = ShaderConfiguration::GetEnumName(document, selectedType);
		ImGui::BeginDisabled(enumType.empty() || enumType == selectedType);

		if (ImGui::Button("Rename Enum Type"))
		{
			std::string error;

			if (DatabaseShaderConfigurations::RenameEnumType(selectedType, enumType, error))
			{
				selectType(enumType);

				//keep a separately edited label in the field until the user saves it.
				if (variableName != savedName)
					std::snprintf(gConfigurationEnumName, sizeof(gConfigurationEnumName), "%s", variableName.c_str());
			}

			SetConfigurationManagementMessage(error);
		}

		ImGui::EndDisabled();
		ImGui::SameLine();
		ImGui::BeginDisabled(variableName.empty() || variableName == savedName);

		if (ImGui::Button("Save Variable Name"))
		{
			std::string error;

			DatabaseShaderConfigurations::SetEnumName(selectedType, variableName, error);

			SetConfigurationManagementMessage(error);
		}

		ImGui::EndDisabled();
	}

	bool DrawShaderConfigurationEnum(const ShaderConfiguration::EnumOptions& options, const std::string& variableName, bool operationRunning)
	{
		const ShaderConfiguration::PropertyDisk& firstOption = *options.front();
		const ShaderConfiguration::PropertyDisk* selectedOption = ShaderConfiguration::GetEnumSelection(options);

		const char* allOptionsOff = "All options off";
		const char* preview = allOptionsOff;

		if (selectedOption)
			preview = selectedOption->name.c_str();

		ImGui::PushID(firstOption.id.c_str());
		const std::string helpText = "Enum Type: " + firstOption.enumType;
		const bool groupSelected = std::any_of(options.begin(), options.end(), [](const ShaderConfiguration::PropertyDisk* option)
		{
			return option->id == gSelectedShaderConfigurationPropertyID;
		});

		if (PropertyWidgets::PrepareSelectableRow(variableName.c_str(), helpText.c_str(), groupSelected) && !groupSelected)
			gSelectedShaderConfigurationPropertyID = firstOption.id;

		bool changed = false;
		ImGui::BeginDisabled(operationRunning);

		if (ImGui::BeginCombo("##EnumValue", preview))
		{
			if (ImGui::Selectable(allOptionsOff, selectedOption == nullptr) && selectedOption)
			{
				ShaderConfiguration::SetEnumSelection(options, {});
				changed = true;
			}

			if (!selectedOption)
				ImGui::SetItemDefaultFocus();

			std::set<std::string> displayedNames;

			for (const ShaderConfiguration::PropertyDisk* option : options)
			{
				if (!displayedNames.insert(option->name).second)
					continue;

				const bool selected = selectedOption && selectedOption->name == option->name;
				if (ImGui::Selectable(option->name.c_str(), selected) && !selected)
				{
					ShaderConfiguration::SetEnumSelection(options, option->name);
					changed = true;
				}

				if (selected)
					ImGui::SetItemDefaultFocus();

				std::string optionHelp = option->name;
				if (!option->description.empty())
					optionHelp += "\n\n" + option->description;

				DrawShaderConfigurationDescriptionTooltip(optionHelp);
			}

			ImGui::EndCombo();
		}

		ImGui::EndDisabled();
		ImGui::PopID();
		return changed;
	}

	bool DrawShaderConfigurationProperty(ShaderConfiguration::PropertyDisk& property, bool operationRunning)
	{
		bool changed = false;
		ImGui::PushID(property.id.c_str());
		std::string helpText = property.description;

		if (helpText.empty())
			helpText = "No description was provided.";

		helpText += "\n\nType: " + property.valueType;
		helpText += "\nDefault: " + property.defaultValue;

		if (!property.valueRange.empty())
			helpText += "\nRange: " + property.valueRange;

		helpText += "\nPath: " + property.sourcePath;

		if (PropertyWidgets::PrepareSelectableRow(property.name.c_str(), helpText.c_str(), gSelectedShaderConfigurationPropertyID == property.id))
			gSelectedShaderConfigurationPropertyID = property.id;

		ImGui::BeginDisabled(operationRunning);

		if (property.valueType == "bool")
		{
			bool value = false;

			if (!ShaderConfiguration::TryGetBoolean(property, value))
			{
				ShaderConfiguration::PropertyDisk defaultProperty = property;
				defaultProperty.value = property.defaultValue;
				ShaderConfiguration::TryGetBoolean(defaultProperty, value);
			}

			if (ImGui::Checkbox("##Value", &value))
			{
				ShaderConfiguration::SetBoolean(property, value);
				changed = true;
			}
		}
		else if (property.valueType == "int")
		{
			int value = 0;

			if (!ShaderConfiguration::TryGetInteger(property, value))
			{
				ShaderConfiguration::PropertyDisk defaultProperty = property;
				defaultProperty.value = property.defaultValue;
				ShaderConfiguration::TryGetInteger(defaultProperty, value);
			}

			float minimum = 0.0f;
			float maximum = 0.0f;
			const bool hasRange = ShaderConfiguration::TryGetRange(property, minimum, maximum);
			bool valueChanged = false;

			if (hasRange)
				valueChanged = ImGui::SliderInt("##Value", &value, static_cast<int>(minimum), static_cast<int>(maximum));
			else
				valueChanged = ImGui::DragInt("##Value", &value, 1.0f);

			if (valueChanged)
			{
				ShaderConfiguration::SetInteger(property, value);
				changed = true;
			}
		}
		else
		{
			const size_t componentCount = ShaderConfiguration::ComponentCount(property);
			std::vector<float> parsedValues;

			if (!ShaderConfiguration::TryGetFloatComponents(property, parsedValues))
			{
				ShaderConfiguration::PropertyDisk defaultProperty = property;
				defaultProperty.value = property.defaultValue;
				ShaderConfiguration::TryGetFloatComponents(defaultProperty, parsedValues);
			}

			float values[4]{};

			for (size_t index = 0; index < componentCount && index < parsedValues.size(); ++index)
			{
				values[index] = parsedValues[index];
			}

			float minimum = 0.0f;
			float maximum = 0.0f;
			const bool hasRange = ShaderConfiguration::TryGetRange(property, minimum, maximum);
			float dragSpeed = 0.01f;

			if (hasRange)
				dragSpeed = (std::max)(0.001f, (maximum - minimum) / 200.0f);

			bool valueChanged = false;

			switch (componentCount)
			{
				case 1:
					if (hasRange)
						valueChanged = ImGui::SliderFloat("##Value", values, minimum, maximum);
					else
						valueChanged = ImGui::DragFloat("##Value", values, dragSpeed);
					break;
				case 2:
					if (hasRange)
						valueChanged = ImGui::SliderFloat2("##Value", values, minimum, maximum);
					else
						valueChanged = ImGui::DragFloat2("##Value", values, dragSpeed);
					break;
				case 3:
					if (hasRange)
						valueChanged = ImGui::SliderFloat3("##Value", values, minimum, maximum);
					else
						valueChanged = ImGui::DragFloat3("##Value", values, dragSpeed);
					break;
				case 4:
					if (hasRange)
						valueChanged = ImGui::SliderFloat4("##Value", values, minimum, maximum);
					else
						valueChanged = ImGui::DragFloat4("##Value", values, dragSpeed);
					break;
				default:
					ImGui::TextDisabled("Unsupported configuration type: %s", property.valueType.c_str());
					break;
			}

			if (valueChanged)
			{
				ShaderConfiguration::SetFloatComponents(property, values, componentCount);

				changed = true;
			}
		}

		ImGui::EndDisabled();
		ImGui::PopID();
		return changed;
	}

	bool SupportsConfigurationDownscale(const std::vector<std::string>& targetIDs, int factor)
	{
		const auto& renderPasses = DatabaseRenderPasses::GetRenderPasses();

		if (targetIDs.empty())
			return false;

		const auto findPass = [&](const std::string& targetID)
		{
			return std::find_if(renderPasses.begin(), renderPasses.end(), [&](const auto& candidate) { return candidate.id == targetID; });
		};

		const auto referencePass = findPass(targetIDs.front());
		if (referencePass == renderPasses.end())
			return false;

		const uint32_t referenceFactor = RenderPass::CurrentDownscaleFactor(referencePass->resolution);

		//a grouped setting offers only factors supported by every selected pass, after each keeps its ratio to the first.
		for (const std::string& targetID : targetIDs)
		{
			const auto renderPass = findPass(targetID);

			if (renderPass == renderPasses.end())
				return false;

			if (renderPass->type == RenderPass::RenderPassType::DownsampleUpsample)
			{
				if (factor < 2 || factor > 1024)
					return false;

				continue;
			}

			uint32_t scaledFactor = 0;
			if (!RenderPass::ScaleGroupedDownscaleFactor(static_cast<uint32_t>(factor), referenceFactor, RenderPass::CurrentDownscaleFactor(renderPass->resolution), scaledFactor))
				return false;
		}

		return !targetIDs.empty();
	}

	bool DrawRenderPassConfigurationProperty(ShaderConfiguration::PropertyDisk& property, bool operationRunning)
	{
		bool changed = false;
		ImGui::PushID(property.id.c_str());
		const std::string& helpText = property.description;

		std::vector<std::string> targetIDs = property.renderPassIDs;
		if (targetIDs.empty() && !property.renderPassID.empty())
			targetIDs.push_back(property.renderPassID);
		if (PropertyWidgets::PrepareSelectableRow(property.name.c_str(), helpText.c_str(), gSelectedShaderConfigurationPropertyID == property.id))
			gSelectedShaderConfigurationPropertyID = property.id;

		ImGui::BeginDisabled(operationRunning);

		if (ShaderConfiguration::IsEnabledRenderPassProperty(property.renderPassPropertyType))
		{
			bool enabled = property.value != "false" && property.value != "0";

			if (ImGui::Checkbox("##RenderPassEnabled", &enabled))
			{
				property.value = "false";

				if (enabled)
					property.value = "true";
				changed = true;
			}
		}
		else
		{
			int downscaleValue = 1;
			ShaderConfiguration::TryGetInteger(property, downscaleValue);
			ImGui::SetNextItemWidth(100.0f);

			if (ImGui::BeginCombo("##RenderPassDownscale", (std::to_string(downscaleValue) + "x").c_str()))
			{
				for (int value = 1; value <= 1024; value *= 2)
				{
					if (!SupportsConfigurationDownscale(targetIDs, value))
						continue;

					const std::string label = std::to_string(value) + "x";

					if (ImGui::Selectable(label.c_str(), downscaleValue == value))
					{
						property.value = std::to_string(value);
						changed = true;
					}
				}

				ImGui::EndCombo();
			}
		}

		ImGui::EndDisabled();
		ImGui::PopID();
		return changed;
	}

	void DrawAddRenderPassProperty(const std::vector<std::string>& categories)
	{
		static int propertyTypeIndex = 0;
		static int categoryIndex = 0;
		static int defaultDownscaleIndex = 0;
		static std::vector<std::string> selectedRenderPassIDs;
		const std::vector<RenderPass::RenderPassDisk>& renderPasses = DatabaseRenderPasses::GetRenderPasses();

		if (selectedRenderPassIDs.empty() && !renderPasses.empty())
			selectedRenderPassIDs.push_back(renderPasses.front().id);

		if (categoryIndex >= static_cast<int>(categories.size()))
			categoryIndex = 0;

		ImGui::SeparatorText("Injector Framework Property");

		PropertyWidgets::PrepareRow("Name");
		ImGui::InputText("##CustomRenderPassName", gRenderPassPropertyName, sizeof(gRenderPassPropertyName));

		PropertyWidgets::PrepareRow("Description");
		ImGui::InputText("##CustomRenderPassDescription", gRenderPassPropertyDescription, sizeof(gRenderPassPropertyDescription));

		PropertyWidgets::PrepareRow("Property type");
		const char* propertyTypeName = "Render Pass Enable (Single)";
		const char* propertyTypeNames[] = {
			"Render Pass Enable (Single)",
			"Render Pass Enable (Multiple)",
			"Render Pass Downscale Factor (Single)",
			"Render Pass Downscale Factor (Multiple)"};
		propertyTypeName = propertyTypeNames[propertyTypeIndex];
		bool multipleProperty = propertyTypeIndex == 1 || propertyTypeIndex == 3;

		if (ImGui::BeginCombo("##CustomRenderPassType", propertyTypeName))
		{
			for (int index = 0; index < 4; ++index)
			{
				if (!ImGui::Selectable(propertyTypeNames[index], propertyTypeIndex == index))
					continue;

				propertyTypeIndex = index;
				if (index == 0 || index == 1)
					std::snprintf(gRenderPassPropertyDefaultValue, sizeof(gRenderPassPropertyDefaultValue), "true");
				else
					std::snprintf(gRenderPassPropertyDefaultValue, sizeof(gRenderPassPropertyDefaultValue), "1");

				multipleProperty = index == 1 || index == 3;
			}

			ImGui::EndCombo();
		}

		selectedRenderPassIDs.erase(
			std::remove_if(selectedRenderPassIDs.begin(), selectedRenderPassIDs.end(), [&renderPasses](const std::string& selectedID)
				{ return std::none_of(renderPasses.begin(), renderPasses.end(), [&selectedID](const RenderPass::RenderPassDisk& renderPass) { return renderPass.id == selectedID; }); }),
			selectedRenderPassIDs.end());

		if (!multipleProperty && selectedRenderPassIDs.size() > 1)
			selectedRenderPassIDs.resize(1);

		if (selectedRenderPassIDs.empty() && !renderPasses.empty())
			selectedRenderPassIDs.push_back(renderPasses.front().id);

		std::string renderPassLabel = "No render passes available";
		if (multipleProperty && !selectedRenderPassIDs.empty())
			renderPassLabel = std::to_string(selectedRenderPassIDs.size()) + " render passes selected";
		else if (!selectedRenderPassIDs.empty())
		{
			const auto selectedPass = std::find_if(renderPasses.begin(), renderPasses.end(), [](const RenderPass::RenderPassDisk& renderPass)
				{ return renderPass.id == selectedRenderPassIDs.front(); });
			if (selectedPass != renderPasses.end())
				renderPassLabel = selectedPass->name + " (" + selectedPass->id + ")";
		}

		PropertyWidgets::PrepareRow("Render pass");

		if (ImGui::BeginCombo("##CustomRenderPassBinding", renderPassLabel.c_str()))
		{
			for (const RenderPass::RenderPassDisk& renderPass : renderPasses)
			{
				const std::string label = renderPass.name + " (" + renderPass.id + ")";
				const bool selected = std::find(selectedRenderPassIDs.begin(), selectedRenderPassIDs.end(), renderPass.id) != selectedRenderPassIDs.end();

				if (multipleProperty && ImGui::Selectable(label.c_str(), selected, ImGuiSelectableFlags_DontClosePopups))
				{
					if (selected)
						selectedRenderPassIDs.erase(std::remove(selectedRenderPassIDs.begin(), selectedRenderPassIDs.end(), renderPass.id), selectedRenderPassIDs.end());
					else
						selectedRenderPassIDs.push_back(renderPass.id);
				}
				else if (!multipleProperty && ImGui::Selectable(label.c_str(), selected))
				{
					selectedRenderPassIDs = {renderPass.id};
				}
			}

			ImGui::EndCombo();
		}

		PropertyWidgets::PrepareRow("Category");

		if (ImGui::BeginCombo("##CustomRenderPassCategory", categories[categoryIndex].c_str()))
		{
			for (size_t index = 0; index < categories.size(); ++index)
			{
				if (ImGui::Selectable(categories[index].c_str(), categoryIndex == static_cast<int>(index)))
					categoryIndex = static_cast<int>(index);
			}

			ImGui::EndCombo();
		}

		if (propertyTypeIndex < 2)
		{
			bool defaultEnabled = gRenderPassPropertyDefaultValue[0] != 'f';

			PropertyWidgets::PrepareRow("Default enabled");

			if (ImGui::Checkbox("##CustomRenderPassDefaultEnabled", &defaultEnabled))
			{
				std::snprintf(gRenderPassPropertyDefaultValue, sizeof(gRenderPassPropertyDefaultValue), "false");

				if (defaultEnabled)
					std::snprintf(gRenderPassPropertyDefaultValue, sizeof(gRenderPassPropertyDefaultValue), "true");
			}
		}
		else
		{
			//changing targets can invalidate a previously selected default.
			if (!SupportsConfigurationDownscale(selectedRenderPassIDs, 1 << defaultDownscaleIndex))
			{
				for (int factorIndex = 0; factorIndex <= 10; ++factorIndex)
				{
					if (!SupportsConfigurationDownscale(selectedRenderPassIDs, 1 << factorIndex))
						continue;

					defaultDownscaleIndex = factorIndex;
					std::snprintf(gRenderPassPropertyDefaultValue, sizeof(gRenderPassPropertyDefaultValue), "%d", 1 << factorIndex);
					break;
				}
			}

			PropertyWidgets::PrepareRow("Default downscale");

			if (ImGui::BeginCombo("##CustomRenderPassDefaultDownscale", (std::to_string(1 << defaultDownscaleIndex) + "x").c_str()))
			{
				for (int factorIndex = 0; factorIndex <= 10; ++factorIndex)
				{
					const int factor = 1 << factorIndex;

					if (!SupportsConfigurationDownscale(selectedRenderPassIDs, factor))
						continue;

					if (ImGui::Selectable((std::to_string(factor) + "x").c_str(), defaultDownscaleIndex == factorIndex))
					{
						defaultDownscaleIndex = factorIndex;
						std::snprintf(gRenderPassPropertyDefaultValue, sizeof(gRenderPassPropertyDefaultValue), "%d", factor);
					}
				}

				ImGui::EndCombo();
			}
		}

		bool validTargetCount = selectedRenderPassIDs.size() == 1;
		if (multipleProperty)
			validTargetCount = selectedRenderPassIDs.size() > 1;
		if (multipleProperty && selectedRenderPassIDs.size() < 2)
			ImGui::TextDisabled("Select at least two render passes for a multiple property.");
		ImGui::BeginDisabled(!validTargetCount);

		if (ImGui::Button("Add property##CustomRenderPassProperty"))
		{
			std::string error;
			const ShaderConfiguration::RenderPassPropertyType propertyTypes[] = {
				ShaderConfiguration::RenderPassPropertyType::Enabled,
				ShaderConfiguration::RenderPassPropertyType::EnabledMultiple,
				ShaderConfiguration::RenderPassPropertyType::DownscalePowerOfTwo,
				ShaderConfiguration::RenderPassPropertyType::DownscalePowerOfTwoMultiple};
			const ShaderConfiguration::RenderPassPropertyType propertyType = propertyTypes[propertyTypeIndex];

			if (DatabaseShaderConfigurations::AddRenderPassProperty(gRenderPassPropertyName, selectedRenderPassIDs, propertyType, gRenderPassPropertyDefaultValue, gRenderPassPropertyDescription, categories[categoryIndex], error))
			{
				gRenderPassPropertyName[0] = '\0';
				gRenderPassPropertyDescription[0] = '\0';
				MarkShaderConfigurationEdited();
				SetConfigurationManagementMessage("");
			}
			else
				SetConfigurationManagementMessage(error);
		}

		ImGui::EndDisabled();
	}
	ShaderConfiguration::PropertyDisk* FindShaderConfigurationPropertyByID(ShaderConfiguration::DocumentDisk& document, const std::string& propertyID)
	{
		for (ShaderConfiguration::PropertyDisk& property : document.properties)
		{
			if (property.id == propertyID)
				return &property;
		}

		return nullptr;
	}

	ShaderConfiguration::PropertyDisk* GetEnumCategoryProperty(const ShaderConfiguration::EnumOptions& options)
	{
		//an uncategorized switch can join an existing dropdown without moving it to Uncategorized.
		const auto categorizedOption = std::find_if(options.begin(), options.end(), [](const ShaderConfiguration::PropertyDisk* option)
		{
			return option->category != "Uncategorized";
		});

		if (categorizedOption != options.end())
			return *categorizedOption;

		return options.front();
	}

	void DrawShaderConfigurationEnumMemberSelector(const ShaderConfiguration::EnumOptions& options, const ShaderConfiguration::PropertyDisk& selectedProperty)
	{
		if (options.size() < 2)
			return;

		if (!PropertyWidgets::BeginCombo("Enum Member", "SelectedShaderPropertyEnumMember", selectedProperty.name.c_str()))
			return;

		for (const ShaderConfiguration::PropertyDisk* option : options)
		{
			const bool selected = option == &selectedProperty;
			const std::string label = option->name + " (" + option->sourceFile + ")##" + option->id;

			if (ImGui::Selectable(label.c_str(), selected))
				gSelectedShaderConfigurationPropertyID = option->id;

			if (selected)
				ImGui::SetItemDefaultFocus();
		}

		ImGui::EndCombo();
	}

	void DrawShaderConfigurationEnumTypeSelector(const ShaderConfiguration::DocumentDisk& document, const ShaderConfiguration::PropertyDisk& property)
	{
		const char* noEnumType = "(NO ENUM TYPE)";
		const char* preview = noEnumType;

		if (!property.enumType.empty())
			preview = property.enumType.c_str();

		if (!PropertyWidgets::BeginCombo("Enum Type", "SelectedShaderPropertyEnumType", preview))
			return;

		std::string selectedType = property.enumType;

		if (ImGui::Selectable("(NO ENUM TYPE)##Ungroup", property.enumType.empty()))
			selectedType.clear();

		if (property.enumType.empty())
			ImGui::SetItemDefaultFocus();

		for (const std::string& enumType : ShaderConfiguration::CollectEnumTypes(document))
		{
			const bool selected = enumType == property.enumType;
			ImGui::PushID(enumType.c_str());

			if (ImGui::Selectable(enumType.c_str(), selected))
				selectedType = enumType;

			if (selected)
				ImGui::SetItemDefaultFocus();

			ImGui::PopID();
		}

		ImGui::EndCombo();

		if (selectedType == property.enumType)
			return;

		std::string error;
		bool valuesChanged = false;

		if (DatabaseShaderConfigurations::SetPropertyEnumType(property.id, selectedType, valuesChanged, error))
			MarkShaderConfigurationEdited(valuesChanged, valuesChanged);

		SetConfigurationManagementMessage(error);
	}

	void DrawSelectedShaderConfigurationProperty(ShaderConfiguration::DocumentDisk& document, const std::vector<std::string>& categories, bool operationRunning)
	{
		ShaderConfiguration::PropertyDisk* selectedProperty = FindShaderConfigurationPropertyByID(document, gSelectedShaderConfigurationPropertyID);

		if (!selectedProperty)
		{
			gSelectedShaderConfigurationPropertyID.clear();
			gEditingShaderConfigurationPropertyID.clear();
		}

		std::string selectedPropertyHeader = "Selected Property###SelectedShaderConfigurationProperty";

		if (selectedProperty)
		{
			std::string propertyName = selectedProperty->name;

			if (selectedProperty->IsEnumOption())
				propertyName = ShaderConfiguration::GetEnumName(document, selectedProperty->enumType);

			selectedPropertyHeader = "Selected Property: " + propertyName + "###SelectedShaderConfigurationProperty";
		}

		if (!ImGui::CollapsingHeader(selectedPropertyHeader.c_str()))
			return;

		if (!selectedProperty)
		{
			ImGui::TextDisabled("No property selected.");
			return;
		}

		ImGui::BeginDisabled(operationRunning);
		ShaderConfiguration::PropertyDisk* categoryProperty = selectedProperty;

		if (selectedProperty->IsEnumOption())
		{
			const auto optionsByType = ShaderConfiguration::CollectEnumOptions(document);
			const auto& options = optionsByType.at(selectedProperty->enumType);
			categoryProperty = GetEnumCategoryProperty(options);
			DrawShaderConfigurationEnumMemberSelector(options, *selectedProperty);
		}

		DrawShaderConfigurationCategorySelector(*categoryProperty, categories);

		//failed metadata writes can restore the document and replace its property storage.
		selectedProperty = FindShaderConfigurationPropertyByID(document, gSelectedShaderConfigurationPropertyID);

		if (selectedProperty->CanJoinEnum())
		{
			DrawShaderConfigurationEnumTypeSelector(document, *selectedProperty);
			selectedProperty = FindShaderConfigurationPropertyByID(document, gSelectedShaderConfigurationPropertyID);
		}

		if (selectedProperty->propertyType == ShaderConfiguration::PropertyType::Shader)
		{
			PropertyWidgets::ReadOnlyText("Shader property", "SelectedShaderPropertyName", selectedProperty->name);
			PropertyWidgets::ReadOnlyText("Description", "SelectedShaderPropertyDescription", selectedProperty->description);
			PropertyWidgets::ReadOnlyText("Value type", "SelectedShaderPropertyType", selectedProperty->valueType);
			PropertyWidgets::ReadOnlyText("Default value", "SelectedShaderPropertyDefault", selectedProperty->defaultValue);
			PropertyWidgets::ReadOnlyText("Value range", "SelectedShaderPropertyRange", selectedProperty->valueRange);
			PropertyWidgets::ReadOnlyText("Source Shader Path", "SelectedShaderPropertySourcePath", selectedProperty->sourcePath);
		}
		else if (selectedProperty->propertyType == ShaderConfiguration::PropertyType::RenderPass)
		{
			if (gEditingShaderConfigurationPropertyID != selectedProperty->id)
			{
				gEditingShaderConfigurationPropertyID = selectedProperty->id;
				std::snprintf(gSelectedPropertyName, sizeof(gSelectedPropertyName), "%s", selectedProperty->name.c_str());
				std::snprintf(gSelectedPropertyDescription, sizeof(gSelectedPropertyDescription), "%s", selectedProperty->description.c_str());
			}

			PropertyWidgets::PrepareRow("Name");
			ImGui::SetNextItemWidth(-FLT_MIN);
			ImGui::InputText("##SelectedRenderPassPropertyName", gSelectedPropertyName, sizeof(gSelectedPropertyName));
			PropertyWidgets::PrepareRow("Description");
			ImGui::InputTextMultiline("##SelectedRenderPassPropertyDescription", gSelectedPropertyDescription, sizeof(gSelectedPropertyDescription), ImVec2(-FLT_MIN, 65.0f));
			std::vector<std::string> targetIDs = selectedProperty->renderPassIDs;
			if (targetIDs.empty() && !selectedProperty->renderPassID.empty())
				targetIDs.push_back(selectedProperty->renderPassID);
			std::string targetLabel;
			for (const std::string& targetID : targetIDs)
			{
				if (!targetLabel.empty())
					targetLabel += ", ";

				const auto renderPass = std::find_if(DatabaseRenderPasses::GetRenderPasses().begin(), DatabaseRenderPasses::GetRenderPasses().end(), [&targetID](const RenderPass::RenderPassDisk& candidate)
					{ return candidate.id == targetID; });
				if (renderPass != DatabaseRenderPasses::GetRenderPasses().end())
					targetLabel += renderPass->name + " (" + targetID + ")";
				else
					targetLabel += targetID;
			}
			PropertyWidgets::ReadOnlyText("Render pass binding", "SelectedRenderPassPropertyBinding", targetLabel);

			std::string propertyTypeName = "Render Pass Enable (Single)";
			if (selectedProperty->renderPassPropertyType == ShaderConfiguration::RenderPassPropertyType::EnabledMultiple)
				propertyTypeName = "Render Pass Enable (Multiple)";
			else if (selectedProperty->renderPassPropertyType == ShaderConfiguration::RenderPassPropertyType::DownscalePowerOfTwo)
				propertyTypeName = "Render Pass Downscale Factor (Single)";
			else if (selectedProperty->renderPassPropertyType == ShaderConfiguration::RenderPassPropertyType::DownscalePowerOfTwoMultiple)
				propertyTypeName = "Render Pass Downscale Factor (Multiple)";

			PropertyWidgets::ReadOnlyText("Property type", "SelectedRenderPassPropertyType", propertyTypeName);
			PropertyWidgets::ReadOnlyText("Default value", "SelectedRenderPassPropertyDefault", selectedProperty->defaultValue);

			if (ImGui::Button("Save property details##SelectedRenderPassProperty"))
			{
				const std::string originalName = selectedProperty->name;
				const std::string originalDescription = selectedProperty->description;
				selectedProperty->name = gSelectedPropertyName;
				selectedProperty->description = gSelectedPropertyDescription;
				std::string error;

				if (!DatabaseShaderConfigurations::SaveCatalog(error))
				{
					selectedProperty->name = originalName;
					selectedProperty->description = originalDescription;
					SetConfigurationManagementMessage(error);
				}
				else
				{
					if (selectedProperty->name != originalName || selectedProperty->description != originalDescription)
						MarkShaderConfigurationEdited(false, false);
					SetConfigurationManagementMessage("");
				}
			}

			ImGui::SameLine();

			if (ImGui::Button("Remove property##SelectedRenderPassProperty"))
			{
				std::string error;

				const std::string selectedPropertyID = selectedProperty->id;

				if (DatabaseShaderConfigurations::RemoveProperty(selectedPropertyID, error))
				{
					gSelectedShaderConfigurationPropertyID.clear();
					gEditingShaderConfigurationPropertyID.clear();
					MarkShaderConfigurationEdited();
					SetConfigurationManagementMessage("");
				}
				else
					SetConfigurationManagementMessage(error);
			}
		}
		else
		{
			PropertyWidgets::ReadOnlyText("Property type", "SelectedConfigurationPropertyType", "Constant buffer (reserved)");
			PropertyWidgets::ReadOnlyText("Property name", "SelectedConfigurationPropertyName", selectedProperty->name);
			PropertyWidgets::ReadOnlyText("Description", "SelectedConfigurationPropertyDescription", selectedProperty->description);
		}

		ImGui::EndDisabled();
	}

	void DrawShaderConfiguration()
	{
		DatabaseShaderConfigurations::EnsureLoaded();
		ProcessShaderConfigurationOperation();
		ShaderConfiguration::DocumentDisk& configurationDocument = DatabaseShaderConfigurations::GetEditableDocument();
		const std::string shaderConfigurationHeader = "Shader Configuration: " + GetShaderConfigurationPresetName(configurationDocument) + "###ShaderConfiguration";

		if (!ImGui::CollapsingHeader(shaderConfigurationHeader.c_str()))
		{
			DrawShaderConfigurationProgress();
			return;
		}

		ImGui::Indent(indentSpace);
		ImGui::Spacing();
		DrawShaderConfigurationManagement(configurationDocument);
		const CategoryList& categoryList = GetShaderConfigurationCategories(configurationDocument);
		const std::vector<std::string>& categories = categoryList.names;
		ImGui::Spacing();
		const auto enumOptionsByType = ShaderConfiguration::CollectEnumOptions(configurationDocument);
		size_t propertyCount = configurationDocument.properties.size();

		for (const auto& [enumType, options] : enumOptionsByType)
			propertyCount -= options.size() - 1;

		const std::string propertiesTitle = "Properties: " + std::to_string(propertyCount) + " | Categories: " + std::to_string(categories.size());
		ImGui::SeparatorText(propertiesTitle.c_str());

		if (gShaderConfigurationDirty)
		{
			ImGui::TextDisabled("(unsaved changes)");
		}

		ImGui::SetNextItemWidth(-FLT_MIN);
		ImGui::InputTextWithHint("##ShaderConfigurationSearch", "Search properties...", gShaderConfigurationSearch, sizeof(gShaderConfigurationSearch));

		const bool expandCategories = ImGui::Button("Expand Categories");
		ImGui::SameLine();
		const bool collapseCategories = ImGui::Button("Collapse Categories");
		DrawShaderConfigurationProgress();

		static std::string previousSearch;
		const std::string lowercaseSearch = StringHelper::LowercaseAscii(StringHelper::TrimWhitespace(gShaderConfigurationSearch));
		const bool operationRunning = ShaderConfigurationOperationIsRunning();
		size_t visiblePropertyCount = 0;

		//count each enum once, but let a match on any option reveal the full dropdown.
		//both lists follow the category order and keep their memory between frames.
		static std::vector<size_t> propertyCountsByCategory;
		static std::vector<std::vector<ShaderConfiguration::PropertyDisk*>> matchesByCategory;
		propertyCountsByCategory.assign(categories.size(), 0);
		matchesByCategory.resize(categories.size());

		for (std::vector<ShaderConfiguration::PropertyDisk*>& matches : matchesByCategory)
			matches.clear();

		size_t categoryIndex = 0;

		for (ShaderConfiguration::PropertyDisk& property : configurationDocument.properties)
		{
			bool matches = lowercaseSearch.empty();
			const std::string* category = &property.category;

			if (property.IsEnumOption())
			{
				const auto& options = enumOptionsByType.at(property.enumType);

				if (options.front() != &property)
					continue;

				category = &GetEnumCategoryProperty(options)->category;

				if (!matches)
				{
					const std::string& variableName = ShaderConfiguration::GetEnumName(configurationDocument, property.enumType);
					matches = StringHelper::LowercaseAscii(variableName).find(lowercaseSearch) != std::string::npos ||
						std::any_of(options.begin(), options.end(), [&lowercaseSearch](const ShaderConfiguration::PropertyDisk* option)
						{
							return ShaderConfigurationPropertyMatchesSearch(*option, lowercaseSearch);
						});
				}
			}
			else if (!matches)
				matches = ShaderConfigurationPropertyMatchesSearch(property, lowercaseSearch);

			//properties are grouped by source file, so neighbors usually share a category.
			if (categories[categoryIndex] != *category)
			{
				const auto knownCategory = categoryList.indices.find(*category);

				//a category missing from the document has no group to appear in.
				if (knownCategory == categoryList.indices.end())
					continue;

				categoryIndex = knownCategory->second;
			}

			++propertyCountsByCategory[categoryIndex];

			if (matches)
				matchesByCategory[categoryIndex].push_back(&property);
		}

		if (ImGui::BeginChild("ShaderConfiguration##PropertyList", ImVec2(0, 260), ImGuiChildFlags_Borders | ImGuiChildFlags_ResizeY))
		{
			//update the header state even for categories hidden by the current search.
			if (expandCategories || collapseCategories)
			{
				for (const std::string& categoryName : categories)
				{
					ImGui::PushID(categoryName.c_str());
					ImGui::GetStateStorage()->SetBool(ImGui::GetID("###ShaderConfigurationCategory"), expandCategories);
					ImGui::PopID();
				}
			}

			//open matching groups once per search so they can still be collapsed while filtering.
			const bool revealSearchMatches = !lowercaseSearch.empty() && lowercaseSearch != previousSearch && !collapseCategories;
			previousSearch = lowercaseSearch;
			size_t sourceGroupStart = 0;

			while (sourceGroupStart < categories.size())
			{
				const auto& matchingProperties = matchesByCategory[sourceGroupStart];
				const size_t matchingPropertyCount = matchingProperties.size();
				const size_t totalPropertyCount = propertyCountsByCategory[sourceGroupStart];

				if (matchingPropertyCount > 0)
				{
					std::string groupLabel = categories[sourceGroupStart] + ": " + std::to_string(totalPropertyCount);

					if (!lowercaseSearch.empty() && matchingPropertyCount != totalPropertyCount)
					{
						groupLabel += " (" + std::to_string(matchingPropertyCount) + " matching)";
					}

					ImGui::PushID(categories[sourceGroupStart].c_str());

					if (revealSearchMatches)
						ImGui::SetNextItemOpen(true, ImGuiCond_Always);

					//keep the header ID stable when property counts or search matches change.
					groupLabel += "###ShaderConfigurationCategory";
					const bool sourceGroupOpen = ImGui::CollapsingHeader(groupLabel.c_str());

					if (ImGui::IsItemHovered(ImGuiHoveredFlags_ForTooltip))
						DrawShaderConfigurationDescriptionTooltip(GetShaderConfigurationCategoryDescription(configurationDocument, categories[sourceGroupStart]));

					if (sourceGroupOpen)
					{
						ImGui::Indent();

						for (ShaderConfiguration::PropertyDisk* matchingProperty : matchingProperties)
						{
							ShaderConfiguration::PropertyDisk& property = *matchingProperty;
							++visiblePropertyCount;

							if (!PropertyWidgets::BeginClippedRow(property.id.c_str()))
								continue;

							bool propertyChanged = false;

							if (property.IsEnumOption())
								propertyChanged = DrawShaderConfigurationEnum(enumOptionsByType.at(property.enumType), ShaderConfiguration::GetEnumName(configurationDocument, property.enumType), operationRunning);
							else if (property.propertyType == ShaderConfiguration::PropertyType::Shader)
								propertyChanged = DrawShaderConfigurationProperty(property, operationRunning);
							else if (property.propertyType == ShaderConfiguration::PropertyType::RenderPass)
								propertyChanged = DrawRenderPassConfigurationProperty(property, operationRunning);
							else
							{
				ImGui::PushID(property.id.c_str());
								const std::string helpText = "Reserved for constant-buffer configuration.";

								if (PropertyWidgets::PrepareSelectableRow(property.name.c_str(), helpText.c_str(), gSelectedShaderConfigurationPropertyID == property.id))
									gSelectedShaderConfigurationPropertyID = property.id;
								ImGui::TextDisabled("Constant-buffer configuration is reserved.");
				ImGui::PopID();
							}

							PropertyWidgets::EndClippedRow();

							if (propertyChanged)
							{
								MarkShaderConfigurationEdited();
							}

						}

						ImGui::Unindent();
					}
					else
					{
						visiblePropertyCount += matchingPropertyCount;
					}

					ImGui::PopID();
				}

				++sourceGroupStart;
			}

			if (configurationDocument.properties.empty())
			{
				ImGui::TextWrapped("No configurable #define properties were found in ModifiedShaders.");
			}
			else if (visiblePropertyCount == 0)
			{
				ImGui::TextUnformatted("No properties match the current search.");
			}
		}

		ImGui::EndChild();
		ImGui::BeginDisabled((configurationDocument.properties.empty() && !gShaderConfigurationNeedsApply) || ShaderConfigurationOperationIsRunning());

		//yellow while edits have not been applied yet; saving the preset alone does not clear this.
		const bool highlightApplyButton = gShaderConfigurationNeedsApply;

		if (highlightApplyButton)
		{
			ImGui::PushStyleColor(ImGuiCol_Button, ImVec4(0.85f, 0.68f, 0.13f, 1.0f));
			ImGui::PushStyleColor(ImGuiCol_ButtonHovered, ImVec4(0.95f, 0.78f, 0.22f, 1.0f));
			ImGui::PushStyleColor(ImGuiCol_ButtonActive, ImVec4(0.75f, 0.58f, 0.08f, 1.0f));
			ImGui::PushStyleColor(ImGuiCol_Text, ImVec4(0.08f, 0.08f, 0.08f, 1.0f));
		}

		if (ImGui::Button("Apply Property Changes##ShaderConfiguration"))
			ApplyShaderConfigurationPropertyChanges();

		if (highlightApplyButton)
			ImGui::PopStyleColor(4);

		ImGui::EndDisabled();

		ImGui::SameLine();
		ImGui::BeginDisabled(ShaderConfigurationOperationIsRunning());

		if (ImGui::Button("Reload Properties##ShaderConfiguration"))
		{
			if (gShaderConfigurationDirty)
				SetConfigurationManagementMessage("Save the current preset before reloading properties.");
			else if (DatabaseShaderConfigurations::QueueReloadProperties())
				gShaderConfigurationFinishedTime = -1.0;
		}

		ImGui::EndDisabled();

		ImGui::SameLine();
		ImGui::BeginDisabled(ShaderConfigurationOperationIsRunning());

		if (ImGui::Button("Force Recompile All##ShaderConfiguration"))
			ApplyShaderConfigurationPropertyChanges(true);

		if (ImGui::IsItemHovered())
			ImGui::SetTooltip("Apply current properties and recompile all shaders.");

		ImGui::EndDisabled();
		ImGui::Spacing();
		if (Globals::gShaderInjectorAdvancedMode)
		{
			DrawSelectedShaderConfigurationProperty(configurationDocument, categories, ShaderConfigurationOperationIsRunning());
			if (ImGui::CollapsingHeader("Configuration Setup###ShaderConfigurationSetup"))
			{
				const std::vector<std::string> currentCategories = ShaderConfigurationCategoryNames(configurationDocument);
				ImGui::SeparatorText("Categories");
				DrawShaderConfigurationCategories(configurationDocument, currentCategories);
				const std::vector<std::string> updatedCategories = ShaderConfigurationCategoryNames(configurationDocument);
				ImGui::BeginDisabled(ShaderConfigurationOperationIsRunning());
				DrawShaderConfigurationEnumSetup(configurationDocument);
				DrawAddRenderPassProperty(updatedCategories);
				ImGui::EndDisabled();
			}
		}

		ImGui::Spacing();
		ImGui::Unindent(indentSpace);
	}
} //namespace ShaderInjectorGUI
