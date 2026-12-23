/* Asks a KosmicKrisp build to do the things Wine and DXVK ask of it.
 *
 * As a Mac program (clang -arch x86_64) it takes the two libraries to load:  probe <loader> <driver>
 * As a Windows program (x86_64-w64-mingw32-gcc) it goes through Wine's vulkan-1.dll and takes nothing.
 *
 * Ends with 0 if everything passed, 1 if something failed, and 2 if the driver loaded but found no GPU it can
 * use. A virtual Mac is the usual reason for that, because KosmicKrisp needs a GPU with Metal 4. */
#ifdef _WIN32
#define VK_USE_PLATFORM_WIN32_KHR
#include <windows.h>
#define SURFACE_EXTENSION "VK_KHR_win32_surface"
#else
#include <dlfcn.h>
#define SURFACE_EXTENSION "VK_EXT_metal_surface"
#endif
#define VK_NO_PROTOTYPES
#include <vulkan/vulkan.h>
#include <stdio.h>
#include <string.h>

#define COUNT(array) (sizeof(array) / sizeof((array)[0]))
#define LOAD(name) \
    PFN_##name name = (PFN_##name)get(instance, #name); \
    if (!name) { printf("FAIL  no %s\n", #name); return 1; }
#define TRY(call) \
    do { VkResult r = (call); if (r != VK_SUCCESS) { printf("FAIL  %s gave %d\n", #call, r); return 1; } } while (0)

static VkExtensionProperties extensions[1024];
static uint32_t extension_count;

static int has(const char *name) {
    for (uint32_t i = 0; i < extension_count; i++)
        if (!strcmp(extensions[i].extensionName, name)) return 1;
    return 0;
}

static int failures;
static void check(const char *what, int ok) {
    printf("%s  %s\n", ok ? "ok  " : "FAIL", what);
    if (!ok) failures++;
}

/* Clears an image on the GPU, copies it into memory and reads it back. */
static int draw(PFN_vkGetInstanceProcAddr get, VkInstance instance, VkPhysicalDevice gpu, VkDevice device, uint32_t family) {
    LOAD(vkGetPhysicalDeviceMemoryProperties) LOAD(vkGetDeviceQueue) LOAD(vkCreateImage) LOAD(vkCreateBuffer)
    LOAD(vkGetImageMemoryRequirements) LOAD(vkGetBufferMemoryRequirements) LOAD(vkAllocateMemory) LOAD(vkMapMemory)
    LOAD(vkBindImageMemory) LOAD(vkBindBufferMemory) LOAD(vkCreateCommandPool) LOAD(vkAllocateCommandBuffers)
    LOAD(vkBeginCommandBuffer) LOAD(vkCmdPipelineBarrier) LOAD(vkCmdClearColorImage) LOAD(vkCmdCopyImageToBuffer)
    LOAD(vkEndCommandBuffer) LOAD(vkQueueSubmit) LOAD(vkQueueWaitIdle)
    enum { side = 64 };

    VkImage image;
    VkImageCreateInfo image_info = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO, .imageType = VK_IMAGE_TYPE_2D, .format = VK_FORMAT_R8G8B8A8_UNORM,
        .extent = {side, side, 1}, .mipLevels = 1, .arrayLayers = 1, .samples = VK_SAMPLE_COUNT_1_BIT,
        .usage = VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT};
    TRY(vkCreateImage(device, &image_info, NULL, &image));
    VkBuffer buffer;
    VkBufferCreateInfo buffer_info = {
        .sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, .size = side * side * 4, .usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT};
    TRY(vkCreateBuffer(device, &buffer_info, NULL, &buffer));

    VkPhysicalDeviceMemoryProperties types;
    vkGetPhysicalDeviceMemoryProperties(gpu, &types);
    VkMemoryRequirements needs[2];
    vkGetImageMemoryRequirements(device, image, &needs[0]);
    vkGetBufferMemoryRequirements(device, buffer, &needs[1]);
    VkDeviceMemory memory[2];
    for (int i = 0; i < 2; i++) {
        VkMemoryPropertyFlags wanted = i ? VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT : 0;
        uint32_t type = 0;
        while (type < types.memoryTypeCount && !((needs[i].memoryTypeBits >> type & 1) &&
               (types.memoryTypes[type].propertyFlags & wanted) == wanted)) type++;
        VkMemoryAllocateInfo info = {
            .sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .allocationSize = needs[i].size, .memoryTypeIndex = type};
        TRY(vkAllocateMemory(device, &info, NULL, &memory[i]));
    }
    TRY(vkBindImageMemory(device, image, memory[0], 0));
    TRY(vkBindBufferMemory(device, buffer, memory[1], 0));

    VkCommandPool pool;
    VkCommandPoolCreateInfo pool_info = {.sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO, .queueFamilyIndex = family};
    TRY(vkCreateCommandPool(device, &pool_info, NULL, &pool));
    VkCommandBuffer commands;
    VkCommandBufferAllocateInfo commands_info = {
        .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO, .commandPool = pool, .commandBufferCount = 1};
    TRY(vkAllocateCommandBuffers(device, &commands_info, &commands));
    VkCommandBufferBeginInfo begin = {.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
    TRY(vkBeginCommandBuffer(commands, &begin));
    VkImageSubresourceRange whole = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1};
    VkImageMemoryBarrier barrier = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER, .dstAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT,
        .oldLayout = VK_IMAGE_LAYOUT_UNDEFINED, .newLayout = VK_IMAGE_LAYOUT_GENERAL,
        .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        .image = image, .subresourceRange = whole};
    vkCmdPipelineBarrier(commands, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT, 0,
                         0, NULL, 0, NULL, 1, &barrier);
    VkClearColorValue colour = {.float32 = {1, 0, 1, 1}};
    vkCmdClearColorImage(commands, image, VK_IMAGE_LAYOUT_GENERAL, &colour, 1, &whole);
    barrier.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
    barrier.dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT;
    barrier.oldLayout = VK_IMAGE_LAYOUT_GENERAL;
    vkCmdPipelineBarrier(commands, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT, 0,
                         0, NULL, 0, NULL, 1, &barrier);
    VkBufferImageCopy copy = {.imageSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1}, .imageExtent = {side, side, 1}};
    vkCmdCopyImageToBuffer(commands, image, VK_IMAGE_LAYOUT_GENERAL, buffer, 1, &copy);
    TRY(vkEndCommandBuffer(commands));

    VkQueue queue;
    vkGetDeviceQueue(device, family, 0, &queue);
    VkSubmitInfo submit = {.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO, .commandBufferCount = 1, .pCommandBuffers = &commands};
    TRY(vkQueueSubmit(queue, 1, &submit, VK_NULL_HANDLE));
    TRY(vkQueueWaitIdle(queue));
    unsigned char *pixels;
    TRY(vkMapMemory(device, memory[1], 0, VK_WHOLE_SIZE, 0, (void **)&pixels));
    int wrong = 0;
    for (int i = 0; i < side * side; i++) wrong += memcmp(pixels + i * 4, "\xff\x00\xff\xff", 4) != 0;
    check("the GPU clears an image and the pixels read back right", wrong == 0);
    return 0;
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
#ifdef _WIN32
    (void)argc; (void)argv;
    HMODULE loader = LoadLibraryA("vulkan-1.dll");
    if (!loader) { printf("FAIL  no vulkan-1.dll: %lu\n", GetLastError()); return 1; }
    PFN_vkGetInstanceProcAddr get = (PFN_vkGetInstanceProcAddr)(void *)GetProcAddress(loader, "vkGetInstanceProcAddr");
#else
    if (argc != 3) { fprintf(stderr, "usage: probe <loader> <driver>\n"); return 64; }
    /* Mesa links the driver with undefined symbols allowed. Resolving them all now is what finds a missing one. */
    if (!dlopen(argv[2], RTLD_NOW | RTLD_LOCAL)) { printf("FAIL  the driver does not load: %s\n", dlerror()); return 1; }
    check("the driver loads with every symbol resolved", 1);
    void *loader = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!loader) { printf("FAIL  the loader does not load: %s\n", dlerror()); return 1; }
    PFN_vkGetInstanceProcAddr get = (PFN_vkGetInstanceProcAddr)dlsym(loader, "vkGetInstanceProcAddr");
#endif
    if (!get) { printf("FAIL  no vkGetInstanceProcAddr\n"); return 1; }

    VkInstance instance = NULL;
    LOAD(vkEnumerateInstanceExtensionProperties) LOAD(vkCreateInstance)
    extension_count = COUNT(extensions);
    TRY(vkEnumerateInstanceExtensionProperties(NULL, &extension_count, extensions));
    check("VK_KHR_surface", has("VK_KHR_surface"));
    check(SURFACE_EXTENSION, has(SURFACE_EXTENSION));

    /* Like Wine, this does not ask for drivers that call themselves portability drivers. */
    VkApplicationInfo app = {.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO, .apiVersion = VK_API_VERSION_1_3};
    VkInstanceCreateInfo info = {.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pApplicationInfo = &app};
    VkResult made = vkCreateInstance(&info, NULL, &instance);
#ifdef _WIN32
    /* Wine looks for GPUs while it makes the instance, so this is where having none shows up. Other faults give the
     * same number. verify.sh reads Wine's log to tell them apart. */
    if (made == VK_ERROR_INITIALIZATION_FAILED && !failures) { printf("none  Wine made no instance\n"); return 2; }
#endif
    if (made != VK_SUCCESS) { printf("FAIL  vkCreateInstance gave %d\n", made); return 1; }
    check("an instance", 1);
    LOAD(vkEnumeratePhysicalDevices) LOAD(vkGetPhysicalDeviceProperties2) LOAD(vkGetPhysicalDeviceFeatures2)
    LOAD(vkEnumerateDeviceExtensionProperties) LOAD(vkGetPhysicalDeviceQueueFamilyProperties) LOAD(vkCreateDevice)

    VkPhysicalDevice gpu;
    uint32_t count = 1;
    VkResult found = vkEnumeratePhysicalDevices(instance, &count, &gpu);
    if (found < 0 && found != VK_ERROR_INITIALIZATION_FAILED) { printf("FAIL  looking for a GPU gave %d\n", found); return 1; }
    if (found < 0 || !count) { printf("none  no GPU that KosmicKrisp can use\n"); return failures ? 1 : 2; }

    VkPhysicalDeviceDriverProperties driver = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRIVER_PROPERTIES};
    VkPhysicalDeviceProperties2 properties = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2, .pNext = &driver};
    vkGetPhysicalDeviceProperties2(gpu, &properties);
    uint32_t version = properties.properties.apiVersion;
    printf("      %s, %s %s, Vulkan %u.%u.%u\n", properties.properties.deviceName, driver.driverName, driver.driverInfo,
           VK_API_VERSION_MAJOR(version), VK_API_VERSION_MINOR(version), VK_API_VERSION_PATCH(version));
    check("the driver is KosmicKrisp", driver.driverID == VK_DRIVER_ID_MESA_KOSMICKRISP);
    check("Vulkan 1.3 or newer", version >= VK_API_VERSION_1_3);

    VkPhysicalDeviceDepthClipEnableFeaturesEXT clip = {
        .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DEPTH_CLIP_ENABLE_FEATURES_EXT};
    VkPhysicalDeviceFeatures2 features = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2, .pNext = &clip};
    vkGetPhysicalDeviceFeatures2(gpu, &features);
    check("fillModeNonSolid", features.features.fillModeNonSolid);
    check("geometryShader", features.features.geometryShader);
    check("depthClipEnable", clip.depthClipEnable);
    extension_count = COUNT(extensions);
    TRY(vkEnumerateDeviceExtensionProperties(gpu, NULL, &extension_count, extensions));
    check("VK_KHR_swapchain", has("VK_KHR_swapchain"));

    VkQueueFamilyProperties families[16];
    count = COUNT(families);
    vkGetPhysicalDeviceQueueFamilyProperties(gpu, &count, families);
    uint32_t family = 0;
    while (family < count && !(families[family].queueFlags & VK_QUEUE_GRAPHICS_BIT)) family++;
    if (family == count) { printf("FAIL  no graphics queue\n"); return 1; }
    float priority = 1;
    VkDeviceQueueCreateInfo queue = {.sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
        .queueFamilyIndex = family, .queueCount = 1, .pQueuePriorities = &priority};
    const char *swapchain = "VK_KHR_swapchain";
    VkDeviceCreateInfo device_info = {.sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
        .queueCreateInfoCount = 1, .pQueueCreateInfos = &queue, .enabledExtensionCount = 1, .ppEnabledExtensionNames = &swapchain};
    VkDevice device;
    TRY(vkCreateDevice(gpu, &device_info, NULL, &device));
    check("a device", 1);
    if (draw(get, instance, gpu, device, family)) return 1;
    return failures ? 1 : 0;
}
