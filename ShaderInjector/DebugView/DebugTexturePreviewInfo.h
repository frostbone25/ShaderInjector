#pragma once

#include <cstdint>
#include <string>

#include <dxgiformat.h>

namespace DebugTextureCapture
{
	//what the GUI shows about the captured texture, copied out under the capture lock.
	struct PreviewInfo
	{
		bool available = false;
		//ImTextureID for the overlay (GPU descriptor handle in the overlay heap); 0 when nothing can be drawn.
		uint64_t textureId = 0;
		std::string sourceLabel;
		std::string resourceName;
		uint64_t resourcePointer = 0;
		uint32_t width = 0;
		uint32_t height = 0;
		uint32_t depthOrArraySize = 0;
		uint32_t mipLevels = 0;
		uint32_t sampleCount = 0;
		DXGI_FORMAT resourceFormat = DXGI_FORMAT_UNKNOWN;
		DXGI_FORMAT viewFormat = DXGI_FORMAT_UNKNOWN;
		std::string sourceState;
		//source mips held by the preview texture: capturedFirstMip .. capturedFirstMip + capturedMipLevels - 1.
		uint32_t capturedFirstMip = 0;
		uint32_t capturedMipLevels = 0;
		//preview-texture mip shown (clamped to capturedMipLevels) and its size.
		uint32_t previewMip = 0;
		uint32_t previewWidth = 0;
		uint32_t previewHeight = 0;
		uint64_t captureCount = 0;
		uint64_t lastCaptureFrame = 0;
		uint64_t currentFrame = 0;
		uint32_t occurrencesLastFrame = 0;
		//part of the texture the game's view covered when it was captured. dynamic resolution renders only this
		//top-left fraction of a full-size scene buffer; the preview crops to it (1 = whole texture).
		float viewFractionX = 1.0f;
		float viewFractionY = 1.0f;
		//last reason a capture was skipped (unsupported format, unresolved RTV, ...).
		std::string status;
	};
} //namespace DebugTextureCapture
