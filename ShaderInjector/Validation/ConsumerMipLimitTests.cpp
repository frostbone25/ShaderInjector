#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include "RenderPass/MipChain/ConsumerMipLimit.h"

using RenderPass::RenderPassDisk;

void Check(bool condition, const char* message)
{
    if (!condition)
        throw std::runtime_error(message);
}

int main(int argumentCount, char** arguments)
try
{
    //older packages must keep generating their entire chain until the author opts in
    auto producer = nlohmann::ordered_json::parse(R"({"id":"velocity","type":"MipChain"})").get<RenderPassDisk>();
    std::vector<RenderPassDisk> passes(1);
    auto& consumer = passes.front();
    consumer.inputs.emplace_back().resourceId = "velocity:MipChain";

    Check(RenderPass::MipChain::ComputeConsumerMipLevelLimit(producer.id + ":MipChain", producer.consumerMipPadding, passes) == 0, "old JSON must default to unlimited");
    producer.consumerMipPadding = 2;
    producer.resolvedMipLevelLimit = 5;
    nlohmann::ordered_json savedProducer = producer;
    Check(savedProducer.at("consumerMipPadding") == 2 && !savedProducer.contains("resolvedMipLevelLimit"), "only author settings should persist");
    Check(RenderPass::MipChain::ComputeConsumerMipLevelLimit(producer.id + ":MipChain", producer.consumerMipPadding, passes) == 3, "base plus two spare levels");

    consumer.resolution.mode = ShaderResource::ResolutionMode::DownscalePowerOfTwo;
    consumer.resolution.downscaleFactor = 4;
    Check(RenderPass::MipChain::ComputeConsumerMipLevelLimit(producer.id + ":MipChain", producer.consumerMipPadding, passes) == 5, "quarter resolution");

    auto& resourceResolution = consumer.runtimeResources.emplace_back().texture.resolution;
    resourceResolution.mode = ShaderResource::ResolutionMode::DownscalePowerOfTwo;
    resourceResolution.downscaleFactor = 32;
    Check(RenderPass::MipChain::ComputeConsumerMipLevelLimit(producer.id + ":MipChain", producer.consumerMipPadding, passes) == 8, "smallest resource wins");

    resourceResolution.mode = ShaderResource::ResolutionMode::Explicit;
    Check(RenderPass::MipChain::ComputeConsumerMipLevelLimit(producer.id + ":MipChain", producer.consumerMipPadding, passes) == 0, "unknown dimensions require a full chain");
    resourceResolution.mode = ShaderResource::ResolutionMode::Inherit;
    consumer.runtimeResources.front().texture.matchReferenceTexture = true;
    Check(RenderPass::MipChain::ComputeConsumerMipLevelLimit(producer.id + ":MipChain", producer.consumerMipPadding, passes) == 0, "reference dimensions require a full chain");
    consumer.runtimeResources.clear();
    consumer.enabled = false;
    Check(RenderPass::MipChain::ComputeConsumerMipLevelLimit(producer.id + ":MipChain", producer.consumerMipPadding, passes) == 0, "disabled consumer skipped");
    consumer.enabled = true;
    consumer.resolution.downscaleFactor = 3;
    Check(RenderPass::MipChain::ComputeConsumerMipLevelLimit(producer.id + ":MipChain", producer.consumerMipPadding, passes) == 0, "invalid factor cannot limit a chain");
    consumer.resolution.downscaleFactor = 4;
    consumer.inputs.clear();
    Check(RenderPass::MipChain::ComputeConsumerMipLevelLimit(producer.id + ":MipChain", producer.consumerMipPadding, passes) == 0, "unreferenced chains stay full");

    //verify the installed graph without modifying the game files
    if (argumentCount == 2)
    {
        passes.clear();

        for (const auto& directory : std::filesystem::directory_iterator(arguments[1]))
        {
            auto path = directory.path() / (directory.path().filename().string() + ".json");

            if (std::filesystem::is_regular_file(path))
                passes.push_back(nlohmann::ordered_json::parse(std::ifstream(path)).get<RenderPassDisk>());
        }

        int checkedChains = 0;

        for (auto& pass : passes)
        {
            if (pass.id != "RenderPass_79" && pass.id != "RenderPass_137")
                continue;

            pass.consumerMipPadding = 2;
            auto levelCount = RenderPass::MipChain::ComputeConsumerMipLevelLimit(pass.id + ":MipChain", pass.consumerMipPadding, passes);
            std::cout << pass.name << " levels " << levelCount << '\n';
            Check(levelCount == 5, "unexpected chain limit in the reference quality package");
            ++checkedChains;
        }

        Check(checkedChains == 2, "reference chains missing");
    }

    std::cout << "Consumer mip checks passed.\n";
    return EXIT_SUCCESS;
}
catch (const std::exception& error)
{
    std::cerr << error.what() << '\n';
    return EXIT_FAILURE;
}
