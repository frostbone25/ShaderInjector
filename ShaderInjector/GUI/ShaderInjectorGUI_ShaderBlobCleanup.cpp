#include "ShaderInjectorGUI.h"

#include <cfloat>
#include <memory>
#include <string>
#include <utility>

//3RD Party
#include "imgui.h"

//custom
#include "IO/ShaderBlobCleanup.h"
#include "ModifiedShader/DatabaseModifiedShaders.h"
#include "RenderPass/DatabaseRenderPasses.h"
#include "RenderPass/RenderPassShaderCompileQueue.h"
#include "ShaderConfiguration/DatabaseShaderConfigurations.h"
#include "StringHelper.h"

namespace ShaderInjectorGUI
{
	namespace
	{
		constexpr const char* cleanupPopupName = "Delete Inactive Shader Blobs?";

		bool AreShadersCompiling()
		{
			const DatabaseModifiedShaders::CompileProgress modifiedShaders = DatabaseModifiedShaders::GetCompileProgress();
			const DatabaseRenderPasses::RenderPassCompileProgress renderPasses = DatabaseRenderPasses::GetRenderPassCompileProgress();
			return modifiedShaders.completed < modifiedShaders.total || renderPasses.completed < renderPasses.total;
		}

		void BeginCleanupScan()
		{
			ShaderBlobCleanup::ActiveBlobs activeBlobs;
			DatabaseModifiedShaders::CollectActiveShaderBlobs(activeBlobs);
			DatabaseRenderPasses::CollectActiveShaderBlobs(activeBlobs);

			//blob names carry the applied settings, so the list is only right until those change or a shader compiles.
			const std::shared_ptr<const ShaderConfiguration::CompileConfiguration> configuration = DatabaseShaderConfigurations::GetAppliedConfiguration();
			ShaderBlobCleanup::BeginScan(std::move(activeBlobs), [configuration]()
			{
				return DatabaseShaderConfigurations::GetAppliedConfiguration() == configuration && !AreShadersCompiling();
			});
		}

		std::string DescribeBlobs(size_t fileCount, uint64_t byteCount)
		{
			return StringHelper::Format("%llu (%.1f MB)", static_cast<unsigned long long>(fileCount), static_cast<double>(byteCount) / (1024.0 * 1024.0));
		}

		void DrawCleanupPopup()
		{
			//the text changes while it is open: stay centered, and wide enough for the title.
			ImGui::SetNextWindowPos(ImGui::GetMainViewport()->GetCenter(), ImGuiCond_Always, ImVec2(0.5f, 0.5f));
			ImGui::SetNextWindowSizeConstraints(ImVec2(ImGui::GetFontSize() * 22.0f, 0.0f), ImVec2(FLT_MAX, FLT_MAX));

			if (!ImGui::BeginPopupModal(cleanupPopupName, nullptr, ImGuiWindowFlags_AlwaysAutoResize))
				return;

			const ShaderBlobCleanup::Status status = ShaderBlobCleanup::GetStatus();
			const std::string deletedBlobs = DescribeBlobs(status.deletedFiles, status.deletedBytes);
			const char* closeLabel = "Close";

			switch (status.state)
			{
				case ShaderBlobCleanup::State::Scanning:
					ImGui::Text("Looking for inactive shader blobs...");
					break;
				case ShaderBlobCleanup::State::Ready:
					if (status.inactiveFiles == 0)
					{
						ImGui::Text("There are no inactive shader blobs.");
						ImGui::Text("Active: %s", DescribeBlobs(status.activeFiles, status.activeBytes).c_str());
						break;
					}

					ImGui::Text("Inactive, will be deleted: %s", DescribeBlobs(status.inactiveFiles, status.inactiveBytes).c_str());
					ImGui::Text("Active, will be kept: %s", DescribeBlobs(status.activeFiles, status.activeBytes).c_str());
					ImGui::Spacing();
					ImGui::Text("Other presets may need to compile their shaders again.");
					ImGui::Spacing();

					if (ImGui::Button("Delete"))
						ShaderBlobCleanup::BeginDelete();

					ImGui::SameLine();
					closeLabel = "Cancel";
					break;
				case ShaderBlobCleanup::State::Deleting:
				{
					const size_t handledFiles = status.deletedFiles + status.failedFiles;
					const float fraction = status.inactiveFiles > 0 ? static_cast<float>(handledFiles) / static_cast<float>(status.inactiveFiles) : 1.0f;
					ImGui::Text("Deleting inactive shader blobs...");
					ImGui::ProgressBar(fraction, ImVec2(ImGui::GetFontSize() * 20.0f, 0.0f));
					break;
				}
				case ShaderBlobCleanup::State::Finished:
					ImGui::Text("Deleted: %s", deletedBlobs.c_str());
					ImGui::Text("Kept: %s", DescribeBlobs(status.activeFiles, status.activeBytes).c_str());

					if (status.failedFiles > 0)
						ImGui::Text("Could not delete: %llu", static_cast<unsigned long long>(status.failedFiles));
					break;
				case ShaderBlobCleanup::State::Outdated:
					ImGui::Text("Stopped: the settings or shaders changed.");
					ImGui::Text("Try again once everything is compiled.");
					ImGui::Text("Deleted: %s", deletedBlobs.c_str());
					break;
				case ShaderBlobCleanup::State::Failed:
					ImGui::Text("The cleanup failed. The log file has the details.");
					break;
				case ShaderBlobCleanup::State::Idle:
					//the result was already closed.
					ImGui::CloseCurrentPopup();
					break;
			}

			if (ImGui::Button(closeLabel))
			{
				//a running delete goes on in the background.
				ShaderBlobCleanup::Reset();
				ImGui::CloseCurrentPopup();
			}

			ImGui::EndPopup();
		}
	} //namespace

	void DrawShaderBlobCleanup()
	{
		const bool compiling = AreShadersCompiling();

		ImGui::BeginDisabled(compiling);

		if (ImGui::Button("Delete Inactive Shader Blobs"))
		{
			BeginCleanupScan();
			ImGui::OpenPopup(cleanupPopupName);
		}

		ImGui::EndDisabled();

		if (ImGui::IsItemHovered(ImGuiHoveredFlags_AllowWhenDisabled))
		{
			ImGui::SetTooltip(compiling
				? "Wait until all shaders are compiled."
				: "Deletes compiled shaders that your current settings do not use,\nsuch as those from other presets. Active ones are kept.\nYou see how many there are before anything is deleted.");
		}

		DrawCleanupPopup();
	}
} //namespace ShaderInjectorGUI
