#pragma once

#include <string>

#include "JsonHelper.h"

namespace ShaderConfiguration
{
	class ShaderConfigurationCategory
	{
	public:
		std::string name;
		std::string description;

		NLOHMANN_ORDERED_DEFINE_TYPE_INTRUSIVE_WITH_DEFAULT(ShaderConfigurationCategory, name, description)
	};
} //namespace ShaderConfiguration
