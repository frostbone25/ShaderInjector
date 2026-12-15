#include "ShaderConfiguration/ShaderConfiguration.h"
#include "ShaderConfiguration/ShaderConfigurationInternal.h"

#include <vector>

#include "StringHelper.h"

namespace ShaderConfiguration
{
	using Internal::ComponentCountForType;
	using Internal::FormatFloat;
	using Internal::FormatFloatComponents;
	using Internal::ParseNumericComponents;
	using Internal::TryParseIntegerText;

	bool TryGetBoolean(const PropertyDisk& property, bool& outValue)
	{
		const std::string lowercaseValue = StringHelper::LowercaseAscii(StringHelper::TrimWhitespace(property.value));

		if (lowercaseValue == "true" || lowercaseValue == "1")
		{
			outValue = true;
			return true;
		}

		if (lowercaseValue == "false" || lowercaseValue == "0")
		{
			outValue = false;
			return true;
		}

		return false;
	}

	bool TryGetInteger(const PropertyDisk& property, int& outValue)
	{
		return TryParseIntegerText(property.value, outValue);
	}

	bool TryGetFloatComponents(const PropertyDisk& property, std::vector<float>& outValues)
	{
		outValues = ParseNumericComponents(property.value);
		return outValues.size() == ComponentCount(property);
	}

	bool TryGetRange(const PropertyDisk& property, float& outMinimum, float& outMaximum)
	{
		const std::vector<float> range = ParseNumericComponents(property.valueRange);

		if (range.size() < 2 || range[0] >= range[1])
			return false;

		outMinimum = range[0];
		outMaximum = range[1];
		return true;
	}

	void SetBoolean(PropertyDisk& property, bool value)
	{
		property.value = "false";
		if (value)
			property.value = "true";
	}

	void SetInteger(PropertyDisk& property, int value)
	{
		property.value = std::to_string(value);
	}

	void SetFloatComponents(PropertyDisk& property, const float* values, size_t componentCount)
	{
		if (!values || componentCount == 0)
			return;

		if (componentCount == 1)
			property.value = FormatFloat(values[0]);
		else
			property.value = FormatFloatComponents(values, componentCount);
	}

	size_t ComponentCount(const PropertyDisk& property)
	{
		return ComponentCountForType(property.valueType);
	}

	std::set<std::string> CollectEnumTypes(const DocumentDisk& document)
	{
		std::set<std::string> enumTypes;

		//a type can be declared in Setup before any shaders use it.
		for (const auto& namedEnum : document.enumNames)
			enumTypes.insert(namedEnum.first);

		for (const PropertyDisk& property : document.properties)
		{
			if (property.IsEnumOption())
				enumTypes.insert(property.enumType);
		}

		return enumTypes;
	}

	std::map<std::string, EnumOptions> CollectEnumOptions(DocumentDisk& document)
	{
		std::map<std::string, EnumOptions> optionsByType;

		for (PropertyDisk& property : document.properties)
		{
			if (property.IsEnumOption())
				optionsByType[property.enumType].push_back(&property);
		}

		return optionsByType;
	}

	const PropertyDisk* GetEnumSelection(const EnumOptions& options)
	{
		for (const PropertyDisk* option : options)
		{
			bool enabled = false;

			if (TryGetBoolean(*option, enabled) && enabled)
				return option;
		}

		return nullptr;
	}

	bool SetEnumSelection(const EnumOptions& options, const std::string& optionName)
	{
		bool changed = false;

		//matching macro names in different files represent the same choice.
		for (PropertyDisk* option : options)
		{
			const bool shouldEnable = option->name == optionName;
			bool wasEnabled = false;

			if (!TryGetBoolean(*option, wasEnabled) || wasEnabled != shouldEnable)
				changed = true;

			SetBoolean(*option, shouldEnable);
		}

		return changed;
	}

	void NormalizeEnumSelections(DocumentDisk& document)
	{
		//legacy presets may enable multiple choices. Keep the first enabled option in source order.
		for (const auto& [enumType, options] : CollectEnumOptions(document))
		{
			const PropertyDisk* selectedOption = GetEnumSelection(options);

			if (selectedOption)
				SetEnumSelection(options, selectedOption->name);
			else
				SetEnumSelection(options, {});
		}
	}

	const std::string& GetEnumName(const DocumentDisk& document, const std::string& enumType)
	{
		const auto name = document.enumNames.find(enumType);

		if (name != document.enumNames.end())
			return name->second;

		return enumType;
	}
} //namespace ShaderConfiguration
