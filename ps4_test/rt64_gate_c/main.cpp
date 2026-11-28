/*
 * Pokémon Stadium Recomp — Phase 6.C, Gates C1 + C2 (first RT64 frames on TV)
 * SPDX-License-Identifier: MIT
 *
 * WHAT THIS IS
 *   Gate B2 (on console) proved the device: extensions 3/3, descriptor indexing +
 *   scalar block layout all true, sane heaps, compute and graphics pipelines
 *   created. This probe puts pixels on the TV using RT64's OWN swap chain.
 *
 *   C1  VulkanSwapChain through the RHI: createCommandQueue(DIRECT) ->
 *       RenderCommandQueue::createSwapChain(nullptr, buffers, B8G8R8A8_UNORM) ->
 *       resize(). There is no parallel swap chain here; the VkSurfaceKHR, the
 *       VkSwapchainKHR, the image views and the present path are all RT64's
 *       (src/vulkan/rt64_vulkan.cpp, VulkanSwapChain::resize/present).
 *
 *   C2  300 frames of acquire -> clear to a signature blue -> submit -> present,
 *       driven exactly like PresentQueue::threadPresent() does it: barrier to
 *       COLOR_WRITE, setFramebuffer, clearColor, barrier to PRESENT, execute with
 *       acquire/draw semaphores, present with the draw semaphore.
 *
 *   The colour is RGB(0.10, 0.30, 0.90) — a vivid blue, deliberately different
 *   from the Phase 5.3C triangle's dark #0D0D1F, so "which build is on screen" is
 *   answerable at a glance.
 *
 * EXTENT NOTE (the known currentExtent = UINT32_MAX risk)
 *   The headless surface reports currentExtent = 0xFFFFFFFF (Gate A2 log), i.e.
 *   "the application chooses". VulkanSwapChain::resize() takes its extent from
 *   VulkanSwapChain::getWindowSize(), whose __ORBIS__ branch is:
 *       currentExtent != UINT32_MAX -> use it, else 1920x1080
 *   so resize() already builds a 1920x1080 swap chain; it does not consume
 *   currentExtent directly. The probe logs min/max/current extent before
 *   resizing so a rejection is diagnosable from the klog alone.
 *
 * NEVER RETURNS FROM main(): Phase 5.3E lesson (SIGSYS after the log closes).
 */

#include <algorithm>
#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <memory>
#include <vector>
#include <unistd.h>

#include <orbis/libkernel.h>

#include "vulkan/rt64_vulkan.h"

namespace RT64 {
    // Defined in src/vulkan/rt64_vulkan.cpp (application.cpp declares it locally).
    extern std::unique_ptr<RenderInterface> CreateVulkanInterface();
}

// RADV's ICD entry point (see rt64_gate_b/main.cpp for why this is the hook).
extern "C" PFN_vkVoidFunction vk_icdGetInstanceProcAddr(VkInstance instance, const char *pName);

static constexpr uint32_t TargetFrames = 300;
static constexpr uint32_t SwapChainBufferCount = 3;
static const RT64::RenderColor SignatureBlue(0.10f, 0.30f, 0.90f, 1.0f);

static void say(const char *fmt, ...) {
    char buf[512];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf) - 2, fmt, ap);
    va_end(ap);
    strcat(buf, "\n");
    sceKernelDebugOutText(0, buf);
    fputs(buf, stdout);
    fflush(stdout);
}

[[noreturn]] static void idle(const char *why) {
    say("%s", why);
    say("GATE_C: idling; exit via PS button (never returning from main)");
    for (;;) {
        sleep(1);
    }
}

static double nowSeconds() {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return double(ts.tv_sec) + double(ts.tv_nsec) * 1e-9;
}

static const char *shaderFormatName(RT64::RenderShaderFormat format) {
    switch (format) {
        case RT64::RenderShaderFormat::DXIL:  return "DXIL";
        case RT64::RenderShaderFormat::SPIRV: return "SPIRV";
        case RT64::RenderShaderFormat::METAL: return "METAL";
        default:                              return "UNKNOWN";
    }
}

int main() {
    say("================================================================");
    say("  Pokemon Stadium PS4 — Phase 6.C: Gates C1+C2 (RT64 swap chain) ");
    say("  librt64.a + RADV (orbis-sdk-v1) + headless WSI, 300 frames    ");
    say("================================================================");

    // =================================================== STEP 1: instance (A2)
    PFN_vkGetInstanceProcAddr loader = reinterpret_cast<PFN_vkGetInstanceProcAddr>(&vk_icdGetInstanceProcAddr);
    RT64::SetVulkanLoaderHook(loader);

    std::unique_ptr<RT64::RenderInterface> renderInterface = RT64::CreateVulkanInterface();
    if (renderInterface == nullptr) {
        idle("GATE_C1_FAIL: RT64::CreateVulkanInterface returned null");
    }

    RT64::VulkanInterface *vulkanInterface = static_cast<RT64::VulkanInterface *>(renderInterface.get());
    if (!vulkanInterface->isValid()) {
        idle("GATE_C1_FAIL: RT64 VulkanInterface is not valid");
    }

    say("GATE_C1_INSTANCE ok (shaderFormat=%s, apiVersion=%u.%u)",
        shaderFormatName(renderInterface->getCapabilities().shaderFormat),
        VK_VERSION_MAJOR(vulkanInterface->appInfo.apiVersion), VK_VERSION_MINOR(vulkanInterface->appInfo.apiVersion));

    // ================================================= STEP 2: device (B1)
    std::unique_ptr<RT64::RenderDevice> device = renderInterface->createDevice();
    if (device == nullptr) {
        idle("GATE_C1_FAIL: RT64 RenderInterface::createDevice() returned null");
    }

    const RT64::RenderDeviceDescription &desc = device->getDescription();
    const RT64::RenderDeviceCapabilities &caps = device->getCapabilities();
    say("GATE_C1_DEVICE ok '%s' vendor=0x%04X dvm=%llu MiB presentWait=%u displayTiming=%u",
        desc.name.c_str(), unsigned(desc.vendor), (unsigned long long)(desc.dedicatedVideoMemory / (1024ull * 1024ull)),
        uint32_t(caps.presentWait), uint32_t(caps.displayTiming));

    // ============================================== STEP 3: C1 — swap chain
    std::unique_ptr<RT64::RenderCommandQueue> queue = device->createCommandQueue(RT64::RenderCommandListType::DIRECT);
    if (!queue) {
        idle("GATE_C1_FAIL: createCommandQueue(DIRECT)");
    }

    // Diagnostic: the swap chain ctor picks format/alpha from these caps, and
    // resize() derives the extent from getWindowSize() (1920x1080 on Orbis when
    // currentExtent is "application chooses").
    {
        RT64::VulkanDevice *vulkanDevice = static_cast<RT64::VulkanDevice *>(device.get());
        RT64::VulkanInterface *vkInterface = static_cast<RT64::VulkanInterface *>(renderInterface.get());
        VkSurfaceKHR probeSurface = VK_NULL_HANDLE;
        VkHeadlessSurfaceCreateInfoEXT surfaceInfo = {};
        surfaceInfo.sType = VK_STRUCTURE_TYPE_HEADLESS_SURFACE_CREATE_INFO_EXT;
        if (vkCreateHeadlessSurfaceEXT(vkInterface->instance, &surfaceInfo, nullptr, &probeSurface) == VK_SUCCESS) {
            VkSurfaceCapabilitiesKHR surfaceCaps = {};
            if (vkGetPhysicalDeviceSurfaceCapabilitiesKHR(vulkanDevice->physicalDevice, probeSurface, &surfaceCaps) == VK_SUCCESS) {
                say("GATE_C1_CAPS currentExtent=%ux%u min=%ux%u max=%ux%u images=%u..%u usage=0x%X",
                    surfaceCaps.currentExtent.width, surfaceCaps.currentExtent.height,
                    surfaceCaps.minImageExtent.width, surfaceCaps.minImageExtent.height,
                    surfaceCaps.maxImageExtent.width, surfaceCaps.maxImageExtent.height,
                    surfaceCaps.minImageCount, surfaceCaps.maxImageCount,
                    unsigned(surfaceCaps.supportedUsageFlags));
            }

            // RT64 asks the WSI for B8G8R8A8_UNORM by name; log what the surface
            // actually offers so a "no compatible format" failure is explainable.
            uint32_t formatCount = 0;
            vkGetPhysicalDeviceSurfaceFormatsKHR(vulkanDevice->physicalDevice, probeSurface, &formatCount, nullptr);
            std::vector<VkSurfaceFormatKHR> surfaceFormats(formatCount);
            if (formatCount > 0) {
                vkGetPhysicalDeviceSurfaceFormatsKHR(vulkanDevice->physicalDevice, probeSurface, &formatCount, surfaceFormats.data());
            }
            say("GATE_C1_FORMATS %u surface format(s)", formatCount);
            for (uint32_t i = 0; i < formatCount && i < 8; i++) {
                say("GATE_C1_FORMATS   [%u] format=%d colorSpace=%d", i, int(surfaceFormats[i].format), int(surfaceFormats[i].colorSpace));
            }

            // The swap chain creates its own surface; this one is only for logging.
            vkDestroySurfaceKHR(vkInterface->instance, probeSurface, nullptr);
        }
    }

    // RenderWindow is an opaque void* on Orbis (rt64_render_interface_types.h);
    // the swap chain builds its own VK_EXT_headless_surface from it.
    std::unique_ptr<RT64::RenderSwapChain> swapChain = queue->createSwapChain(nullptr, SwapChainBufferCount, RT64::RenderFormat::B8G8R8A8_UNORM);
    if (!swapChain) {
        idle("GATE_C1_FAIL: createSwapChain returned null");
    }

    RT64::VulkanSwapChain *vulkanSwapChain = static_cast<RT64::VulkanSwapChain *>(swapChain.get());
    if (vulkanSwapChain->surface == VK_NULL_HANDLE) {
        idle("GATE_C1_FAIL: VulkanSwapChain has no VkSurfaceKHR (see stderr)");
    }
    say("GATE_C1_SWAPCHAIN surface ok (%p), needsResize=%u", (void *)vulkanSwapChain->surface, uint32_t(swapChain->needsResize()));
    say("GATE_C1_SWAPCHAIN picked format=%d colorSpace=%d buffers=%u",
        int(vulkanSwapChain->pickedSurfaceFormat.format), int(vulkanSwapChain->pickedSurfaceFormat.colorSpace),
        vulkanSwapChain->textureCount);

    // The ctor prepares surface/format/alpha but does not create the VkSwapchainKHR;
    // resize() is what the present queue uses whenever needsResize() is true.
    if (!swapChain->resize()) {
        say("GATE_C1_FAIL: VulkanSwapChain::resize() returned false");
        idle("GATE_C1_FAIL: swap chain creation");
    }

    if ((vulkanSwapChain->vk == VK_NULL_HANDLE) || (swapChain->getTextureCount() == 0)) {
        idle("GATE_C1_FAIL: swap chain has no VkSwapchainKHR or no images");
    }

    say("GATE_C1_SWAPCHAIN ok VkSwapchainKHR=%p %ux%u images=%u format=B8G8R8A8_UNORM presentMode=%d vsync=%u",
        (void *)vulkanSwapChain->vk, swapChain->getWidth(), swapChain->getHeight(), swapChain->getTextureCount(),
        int(vulkanSwapChain->createdPresentMode), uint32_t(swapChain->isVsyncEnabled()));
    say("GATE_C1_PASS swap chain created by RT64 (resize() path, extent from getWindowSize)");

    // =========================================== STEP 4: C2 — 300 frames
    std::unique_ptr<RT64::RenderCommandList> commandList = queue->createCommandList(RT64::RenderCommandListType::DIRECT);
    std::unique_ptr<RT64::RenderCommandSemaphore> acquiredSemaphore = device->createCommandSemaphore();
    std::unique_ptr<RT64::RenderCommandSemaphore> drawSemaphore = device->createCommandSemaphore();
    std::unique_ptr<RT64::RenderCommandFence> fence = device->createCommandFence();
    if (!commandList || !acquiredSemaphore || !drawSemaphore || !fence) {
        idle("GATE_C2_FAIL: command list / semaphores / fence");
    }

    // One framebuffer per swap chain image, exactly like PresentQueue does it.
    std::vector<std::unique_ptr<RT64::RenderFramebuffer>> framebuffers;
    auto rebuildFramebuffers = [&]() -> bool {
        framebuffers.clear();
        const uint32_t textureCount = swapChain->getTextureCount();
        framebuffers.resize(textureCount);
        for (uint32_t i = 0; i < textureCount; i++) {
            const RT64::RenderTexture *swapChainTexture = swapChain->getTexture(i);
            framebuffers[i] = device->createFramebuffer(RT64::RenderFramebufferDesc(&swapChainTexture, 1));
            if (!framebuffers[i]) {
                return false;
            }
        }
        return true;
    };

    if (!rebuildFramebuffers()) {
        idle("GATE_C2_FAIL: createFramebuffer for swap chain images");
    }
    say("GATE_C2_FRAMEBUFFERS ok (%u framebuffers, %ux%u)", uint32_t(framebuffers.size()), swapChain->getWidth(), swapChain->getHeight());

    const double startTime = nowSeconds();
    uint32_t presentedFrames = 0;
    uint32_t acquireFailures = 0;
    uint32_t presentFailures = 0;
    uint32_t resizeRetries = 0;
    double firstFrameTime = 0.0;

    for (uint32_t frame = 0; frame < TargetFrames; frame++) {
        uint32_t imageIndex = 0;
        if (!swapChain->acquireTexture(acquiredSemaphore.get(), &imageIndex)) {
            acquireFailures++;
            say("GATE_C2_WARN acquireTexture failed at frame %u", frame);
            break;
        }

        if (imageIndex >= framebuffers.size()) {
            idle("GATE_C2_FAIL: acquired image index outside the framebuffer set");
        }

        RT64::RenderTexture *swapChainTexture = swapChain->getTexture(imageIndex);
        commandList->begin();
        commandList->barriers(RT64::RenderBarrierStage::GRAPHICS, RT64::RenderTextureBarrier(swapChainTexture, RT64::RenderTextureLayout::COLOR_WRITE));
        commandList->setFramebuffer(framebuffers[imageIndex].get());
        commandList->clearColor(0, SignatureBlue);
        commandList->barriers(RT64::RenderBarrierStage::NONE, RT64::RenderTextureBarrier(swapChainTexture, RT64::RenderTextureLayout::PRESENT));
        commandList->end();

        {
            const RT64::RenderCommandList *lists = commandList.get();
            RT64::RenderCommandSemaphore *waitSemaphore = acquiredSemaphore.get();
            RT64::RenderCommandSemaphore *signalSemaphore = drawSemaphore.get();
            queue->executeCommandLists(&lists, 1, &waitSemaphore, 1, &signalSemaphore, 1, fence.get());
            queue->waitForCommandFence(fence.get());
        }

        if (caps.presentWait) {
            swapChain->wait();
        }

        RT64::RenderCommandSemaphore *presentWaitSemaphore = drawSemaphore.get();
        if (!swapChain->present(imageIndex, &presentWaitSemaphore, 1)) {
            presentFailures++;
            say("GATE_C2_WARN present failed at frame %u (image %u)", frame, imageIndex);

            // Same recovery the present queue performs: recreate the swap chain.
            if (resizeRetries >= 3) {
                break;
            }

            resizeRetries++;
            if (!swapChain->resize() || !rebuildFramebuffers()) {
                say("GATE_C2_FAIL: swap chain could not be recreated after present failure");
                break;
            }
            say("GATE_C2_WARN swap chain recreated (%ux%u)", swapChain->getWidth(), swapChain->getHeight());
            continue;
        }

        presentedFrames++;
        if (presentedFrames == 1) {
            firstFrameTime = nowSeconds();
            say("GATE_C2_FIRST_FRAME image=%u at %.3f s", imageIndex, firstFrameTime - startTime);
        }
    }

    const double endTime = nowSeconds();
    const double elapsed = endTime - startTime;
    const double fps = (elapsed > 0.0) ? (double(presentedFrames) / elapsed) : 0.0;
    const double firstFrameLatency = (firstFrameTime > 0.0) ? (firstFrameTime - startTime) : -1.0;

    say("GATE_C2_METRICS frames=%u/%u errors(acquire=%u present=%u resizes=%u)",
        presentedFrames, TargetFrames, acquireFailures, presentFailures, resizeRetries);
    say("GATE_C2_METRICS elapsed=%.3f s firstFrame=%.3f s fps=%.2f", elapsed, firstFrameLatency, fps);
    say("GATE_C2_METRICS clear=RGB(%.2f, %.2f, %.2f) swapchain=%ux%u images=%u",
        SignatureBlue.r, SignatureBlue.g, SignatureBlue.b, swapChain->getWidth(), swapChain->getHeight(), swapChain->getTextureCount());

    if ((presentedFrames == 0) || (acquireFailures > 0) || (presentFailures > 0)) {
        idle("GATE_C2_FAIL: frames were not presented cleanly (see GATE_C2_METRICS above)");
    }

    say("GATE_C2_PASS %u frames presented through RT64's VulkanSwapChain", presentedFrames);
    idle("GATE_C2 done");
}
