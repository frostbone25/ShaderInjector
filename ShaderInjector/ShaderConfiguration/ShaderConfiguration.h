#pragma once

#include "ShaderConfiguration/DocumentDisk.h"
#include "ShaderConfiguration/PropertyDisk.h"
#include "ShaderConfiguration/PresetDisk.h"
#include "ShaderConfiguration/ShaderConfigurationCategories.h"

#include <cstddef>
#include <set>
#include <string>
#include <vector>

namespace ShaderConfiguration
{
	bool WriteJson(const std::string& path, const DocumentDisk& document);
	bool LoadJson(const std::string& path, DocumentDisk& outDocument);
	bool WritePresetJson(const std::string& path, const PresetDisk& preset);
	bool WritePresetAtomically(const std::string& path, const PresetDisk& preset, std::string& outError);
	bool LoadPresetJson(const std::string& path, PresetDisk& outPreset);
	bool WriteCatalogAndPreset(const std::string& catalogPath, const std::string& presetPath, const DocumentDisk& document, const PresetDisk& preset, std::string& outError);
	std::string GetPresetFileName(const std::string& presetID);
	std::string CreatePresetID(const std::string& name, const std::vector<PresetDisk>& presets, const std::string& presetsDirectory);
	std::vector<PresetDisk> LoadPresetDirectory(const std::string& presetsDirectory);

	bool ParseShaderSource(
		const std::string& relativeSourcePath,
		const std::string& sourceText,
		std::vector<PropertyDisk>& outProperties);

	bool RewriteShaderSource(
		const std::string& sourceText,
		const std::vector<const PropertyDisk*>& properties,
		std::string& outSourceText,
		std::string& outError);

	bool TryGetBoolean(const PropertyDisk& property, bool& outValue);
	bool TryGetInteger(const PropertyDisk& property, int& outValue);
	bool TryGetFloatComponents(const PropertyDisk& property, std::vector<float>& outValues);
	bool TryGetRange(const PropertyDisk& property, float& outMinimum, float& outMaximum);

	void SetBoolean(PropertyDisk& property, bool value);
	void SetInteger(PropertyDisk& property, int value);
	void SetFloatComponents(PropertyDisk& property, const float* values, size_t componentCount);
	size_t ComponentCount(const PropertyDisk& property);

	using EnumOptions = std::vector<PropertyDisk*>;
	std::set<std::string> CollectEnumTypes(const DocumentDisk& document);
	std::map<std::string, EnumOptions> CollectEnumOptions(DocumentDisk& document);
	const PropertyDisk* GetEnumSelection(const EnumOptions& options);
	bool SetEnumSelection(const EnumOptions& options, const std::string& optionName);
	void NormalizeEnumSelections(DocumentDisk& document);
	const std::string& GetEnumName(const DocumentDisk& document, const std::string& enumType);
} //namespace ShaderConfiguration
