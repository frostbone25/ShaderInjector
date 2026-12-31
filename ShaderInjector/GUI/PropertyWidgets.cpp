#include "GUI/PropertyWidgets.h"

#include <algorithm>
#include <cstring>
#include <cmath>
#include <unordered_map>
#include "imgui_internal.h"

namespace PropertyWidgets
{
	void ReadOnlyText(const char* label, const char* controlID, const std::string& value)
	{
		//use an owned buffer for ImGui's mutable input API without exposing the underlying shader settings.
		std::string displayValue = value;
		PrepareRow(label);
		ImGui::InputText(HiddenControlID(controlID).c_str(), displayValue.data(), displayValue.size() + 1, ImGuiInputTextFlags_ReadOnly);
	}

	std::string HiddenControlID(const char* controlID)
	{
		if (controlID[0] == '#' && controlID[1] == '#')
			return controlID;

		//the ### suffix restarts ImGui's ID hash, preserving the original visible-label ID.
		return std::string("###") + controlID;
	}

	//rows find the one drawn before them through the window's storage, so other widgets can sit between them.
	struct RowStorageKeys
	{
		ImGuiID frame = ImHashStr("PropertyWidgets.LastRowFrame");
		ImGuiID bottom = ImHashStr("PropertyWidgets.NextRowY");
		ImGuiID start = ImHashStr("PropertyWidgets.LastRowX");
	};

	static const RowStorageKeys& RowKeys()
	{
		static const RowStorageKeys keys;

		return keys;
	}

	//only remove the normal item gap when another property directly follows this one.
	static float FindRowTop()
	{
		const RowStorageKeys& keys = RowKeys();
		const ImGuiStorage* storage = ImGui::GetStateStorage();
		const float cursorY = ImGui::GetCursorPosY();

		if (storage->GetInt(keys.frame, -1) == ImGui::GetFrameCount() && std::fabs(storage->GetFloat(keys.bottom) - cursorY) < 1.0f && std::fabs(storage->GetFloat(keys.start) - ImGui::GetCursorPosX()) < 1.0f)
			return cursorY - ImGui::GetStyle().ItemSpacing.y;

		return cursorY;
	}

	static void RememberRow(float nextRowY, float rowStart)
	{
		const RowStorageKeys& keys = RowKeys();
		ImGuiStorage* storage = ImGui::GetStateStorage();

		storage->SetInt(keys.frame, ImGui::GetFrameCount());
		storage->SetFloat(keys.bottom, nextRowY);
		storage->SetFloat(keys.start, rowStart);
	}

	//a wrapped label makes the height depend on the width and font size it was drawn with.
	struct ClippedRowLayout
	{
		float width = 0.0f;
		float fontSize = 0.0f;
		float height = 0.0f;
	};

	struct ClippedRow
	{
		ImGuiID id = 0;
		ClippedRowLayout layout;
		float top = 0.0f;
		bool activeItemSeenBefore = false;
		bool focusedItemSeenBefore = false;
	};

	static std::unordered_map<ImGuiID, ClippedRowLayout> clippedRowLayouts;
	static ClippedRow currentClippedRow;
	static ImGuiID activeClippedRowID = 0;
	static ImGuiID focusedClippedRowID = 0;

	static bool ActiveItemWasSubmitted()
	{
		const ImGuiContext& context = *ImGui::GetCurrentContext();

		return context.ActiveId != 0 && context.ActiveIdIsAlive == context.ActiveId;
	}

	bool BeginClippedRow(const char* rowID)
	{
		const ImGuiContext& context = *ImGui::GetCurrentContext();
		ImGuiWindow* window = ImGui::GetCurrentWindow();

		ClippedRow row;
		row.id = window->GetID(rowID);
		row.layout.width = ImGui::GetContentRegionAvail().x;
		row.layout.fontSize = ImGui::GetFontSize();
		row.top = FindRowTop();

		const auto knownLayout = clippedRowLayouts.find(row.id);
		const bool heightIsKnown = knownLayout != clippedRowLayouts.end() &&
			knownLayout->second.width == row.layout.width &&
			knownLayout->second.fontSize == row.layout.fontSize;

		//an item that stops being submitted loses its edit or keyboard focus.
		const bool rowIsInUse = (row.id == activeClippedRowID && context.ActiveId != 0) || row.id == focusedClippedRowID;
		const bool everyRowIsNeeded = context.NavAnyRequest || !context.OpenPopupStack.empty();

		if (clipHiddenRows && heightIsKnown && !rowIsInUse && !everyRowIsNeeded)
		{
			const float screenTop = ImGui::GetCursorScreenPos().y + row.top - ImGui::GetCursorPosY();
			const float screenBottom = screenTop + knownLayout->second.height;

			if (screenBottom < window->ClipRect.Min.y || screenTop > window->ClipRect.Max.y)
			{
				const float rowStart = ImGui::GetCursorPosX();
				ImGui::SetCursorPosY(row.top);
				ImGui::ItemSize(ImVec2(0.0f, knownLayout->second.height));
				RememberRow(ImGui::GetCursorPosY(), rowStart);

				return false;
			}
		}

		row.activeItemSeenBefore = ActiveItemWasSubmitted();
		row.focusedItemSeenBefore = context.NavIdIsAlive;
		currentClippedRow = row;

		return true;
	}

	void EndClippedRow()
	{
		const ImGuiContext& context = *ImGui::GetCurrentContext();
		ClippedRow& row = currentClippedRow;

		row.layout.height = ImGui::GetCursorPosY() - ImGui::GetStyle().ItemSpacing.y - row.top;
		clippedRowLayouts[row.id] = row.layout;

		//remember which row holds the item in use, so scrolling it away does not end the edit.
		if (!row.activeItemSeenBefore && ActiveItemWasSubmitted())
			activeClippedRowID = row.id;
		else if (activeClippedRowID == row.id)
			activeClippedRowID = 0;

		if (!row.focusedItemSeenBefore && context.NavIdIsAlive)
			focusedClippedRowID = row.id;
		else if (focusedClippedRowID == row.id)
			focusedClippedRowID = 0;
	}

	static bool PreparePropertyRow(const char* label, const char* helpText, bool selectable, bool selected, float controlHeight)
	{
		ImGuiWindow* window = ImGui::GetCurrentWindow();
		const float connectedRowTop = FindRowTop();

		if (connectedRowTop != ImGui::GetCursorPosY())
			ImGui::SetCursorPosY(connectedRowTop);

		//measure from the current content region so indentation, child panels, and resizing all work naturally.
		const float rowStart = ImGui::GetCursorPosX();
		const float rowTop = ImGui::GetCursorPosY();
		const float rowWidth = ImGui::GetContentRegionAvail().x;
		const float labelColumnWidth = rowWidth * labelWidthFraction;
		const ImGuiStyle& style = ImGui::GetStyle();
		const ImVec2 cellPadding = style.FramePadding;
		const ImVec2 rowPosition = ImGui::GetCursorScreenPos();
		const float controlStart = rowStart + labelColumnWidth + cellPadding.x;
		const float controlWidth = (std::max)(1.0f, rowWidth - labelColumnWidth - cellPadding.x * 2.0f);

		const char* visibleLabelEnd = std::strstr(label, "##");
		std::string visibleLabel = label;

		if (visibleLabelEnd)
			visibleLabel.assign(label, visibleLabelEnd);

		//both cells share a height, including enough room for wrapped labels and padding around the control.
		const float labelTextWidth = (std::max)(1.0f, labelColumnWidth - cellPadding.x * 2.0f);
		const ImVec2 labelTextSize = ImGui::CalcTextSize(visibleLabel.c_str(), nullptr, false, labelTextWidth);
		const float minimumControlHeight = (std::max)(ImGui::GetFrameHeight(), controlHeight);
		const float rowHeight = (std::max)(minimumControlHeight, labelTextSize.y + style.FramePadding.y * 2.0f) + cellPadding.y * 2.0f;
		const ImVec2 columnBoundary(rowPosition.x + labelColumnWidth, rowPosition.y);
		const ImVec2 rowBottomRight(rowPosition.x + rowWidth, rowPosition.y + rowHeight);

		ImVec4 cellBackground = style.Colors[ImGuiCol_WindowBg];
		cellBackground.x *= 0.8f;
		cellBackground.y *= 0.8f;
		cellBackground.z *= 0.8f;

		const ImU32 backgroundColor = ImGui::GetColorU32(cellBackground);
		const ImU32 borderColor = ImGui::GetColorU32(ImGuiCol_Border);
		ImDrawList* drawList = ImGui::GetWindowDrawList();

		//draw the encompassing cells before the widgets so their normal hover and active colors remain intact.
		drawList->AddRectFilled(rowPosition, ImVec2(columnBoundary.x, rowBottomRight.y), backgroundColor);
		drawList->AddRectFilled(columnBoundary, rowBottomRight, backgroundColor);
		drawList->AddRect(rowPosition, ImVec2(columnBoundary.x, rowBottomRight.y), borderColor);
		drawList->AddRect(columnBoundary, rowBottomRight, borderColor);

		//reserve the full row through the label item, so short controls cannot overlap the next wrapped-label row.
		bool clicked = false;

		if (selectable)
		{
			//use the full label cell as the button, including wrapped names and keyboard navigation.
			clicked = ImGui::InvisibleButton("##PropertySelection", ImVec2(labelColumnWidth, rowHeight), ImGuiButtonFlags_EnableNav);
			ImU32 labelColor = backgroundColor;

			if (selected)
				labelColor = ImGui::GetColorU32(ImGuiCol_Header);

			if (ImGui::IsItemHovered())
				labelColor = ImGui::GetColorU32(ImGuiCol_ButtonHovered);

			if (ImGui::IsItemActive())
				labelColor = ImGui::GetColorU32(ImGuiCol_ButtonActive);

			drawList->AddRectFilled(ImVec2(rowPosition.x + 1.0f, rowPosition.y + 1.0f), ImVec2(columnBoundary.x - 1.0f, rowBottomRight.y - 1.0f), labelColor);
		}
		else
			ImGui::Dummy(ImVec2(labelColumnWidth, rowHeight));

		drawList->AddText(ImGui::GetFont(), ImGui::GetFontSize(), ImVec2(rowPosition.x + cellPadding.x, rowPosition.y + cellPadding.y + style.FramePadding.y), ImGui::GetColorU32(ImGuiCol_Text), visibleLabel.c_str(), nullptr, labelTextWidth);

		if (helpText && *helpText && ImGui::IsItemHovered(ImGuiHoveredFlags_DelayShort | ImGuiHoveredFlags_AllowWhenDisabled))
		{
			ImGui::BeginTooltip();
			ImGui::PushTextWrapPos(ImGui::GetFontSize() * 32.0f);
			ImGui::TextUnformatted(helpText);
			ImGui::PopTextWrapPos();
			ImGui::EndTooltip();
		}

		//avoid groups and tables here: they would replace LastItemData after the caller draws its control.
		ImGui::SameLine();
		ImGui::SetCursorPosX(controlStart);
		ImGui::SetCursorPosY(rowTop + cellPadding.y);

		//native vector widgets use SameLine internally; their line origin must include the cell inset too.
		window->DC.CursorPosPrevLine.y += cellPadding.y;
		window->DC.CurrLineSize.y -= cellPadding.y;
		window->DC.PrevLineSize.y -= cellPadding.y;
		RememberRow(rowTop + rowHeight + style.ItemSpacing.y, rowStart);
		ImGui::SetNextItemWidth(controlWidth);

		return clicked;
	}

	void PrepareRow(const char* label, const char* helpText, float controlHeight)
	{
		PreparePropertyRow(label, helpText, false, false, controlHeight);
	}

	bool PrepareSelectableRow(const char* label, const char* helpText, bool selected)
	{
		return PreparePropertyRow(label, helpText, true, selected, 0.0f);
	}
} //namespace PropertyWidgets

