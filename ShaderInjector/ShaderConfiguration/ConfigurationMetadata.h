#pragma once

#include <string>
#include <vector>

namespace ShaderConfiguration::Internal
{
	struct ConfigurationMetadata
	{
		bool noConfiguration = false;
		bool hasConfigurationTag = false;
		std::string type;
		std::string defaultValue;
		std::string range;
		std::string category = "Uncategorized";
		std::string enumType;
		std::vector<std::string> descriptionLines;
	};
} //namespace ShaderConfiguration::Internal
