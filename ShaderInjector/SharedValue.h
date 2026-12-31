#pragma once

#include <memory>
#include <utility>

//a read-only value that every copy of its owner shares. copying costs one reference count, whatever the value holds, and
//the value is freed with its last owner. replace the whole value to change it; an empty one reads as T{}.
template <typename T>
class SharedValue
{
	std::shared_ptr<const T> value;

  public:
	SharedValue() = default;

	SharedValue(T newValue)
		: value(std::make_shared<const T>(std::move(newValue)))
	{
	}

	const T& operator*() const
	{
		static const T empty{};

		if (!value)
			return empty;

		return *value;
	}

	const T* operator->() const
	{
		return &**this;
	}

	void Reset()
	{
		value.reset();
	}
};
