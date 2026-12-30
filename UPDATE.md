# Update Guide

For existing users who already have the mod installed and want to learn how to update...

## Switching installation methods

Keep the same preset and installation method for routine updates.
Extract the standalone ZIP into `End/Binaries/Win64` or the reLink ZIP
into the game root containing `End`. Install only one ZIP per update.
For reLink, update `dsound.dll` and `reFramework.json` together. An older
`loadLibrary` manifest cannot start the new managed DLL.

To switch, close the game and back up your settings. Uninstall the old
package through the same method you used to install it. For manual installs,
remove only Shader Injector's previous `dsound.dll` and accompanying
`.sha256`, `.release.json`, and `reLink-SDK-LICENSE.txt` files. The standalone copy lives in
`End/Binaries/Win64`. The managed copy lives in `End/Mods/ShaderInjector`
alongside its `reFramework.json`, which should also be removed when
switching to standalone. Both layouts use the shader data and settings in
`End/Binaries/Win64`. Follow [Step 2](INSTALL.md#step-2-install-the-mod)
for the new layout.

# Updating from 1.5.1

**For users who are updating from an older version i.e. before 2.0 I highly recomend nuking the original Shader Injector installation completely.** This is so that way you can start completely clean without any residual files. So in your directory game directory delete everything...

**NOTE: If you are updating even with 2.0+ and want to ensure a very clean install/update, you can still follow the steps here to completely nuke the original installation and drop in the new one.**

![delete-old](GithubContent/Update/delete-old.png)

Once you have deleted/nuked the original shader injector install you are also going to want to delete the shader cache just like you did during installation. Shader Cache for Final Fantasy 7 Rebirth is stored in this path...

```
~/Documents/My Games/FINAL FANTASY VII REBIRTH/Saved
```

<p float="left">
    <img src="GithubContent/Install/step1-a1.png" width="32%" />
    <img src="GithubContent/Install/step1-b1.png" width="32%" />
    <img src="GithubContent/Install/step1-c1.png" width="32%" />
</p>

You will see a ```D3DDriverByteCodeBlob``` file, **simply delete it!**

<p float="left">
    <img src="GithubContent/Install/step1-d1.png" width="49%" />
    <img src="GithubContent/Install/step1-e1.png" width="49%" />
</p>

Then from here you can just simply drop in the new shader injector files into the game directory to install the mod.

<p float="left">
    <img src="GithubContent/Update/step1.png" width="49%" />
    <img src="GithubContent/Update/step2.png" width="49%" />
</p>

And you should be done! Shader Injector 2.0 automates the process of finding and creating shaders when in-game so you don't have to do any more setup.

# Updates *(2.0 or after)*

**NOTE 1: For the most part you do not need to rebuild the game shader cache, unless if a new shader injector update intorduces a brand new modified shader. You do not need to delete your previous Shader Targets and can keep them from before.**

**NOTE 2: If you are updating want to ensure a very clean install/update, you can follow the steps for [this section](#updating-from-151) to completely nuke the original installation and drop in the new one.**

Updating is simple, simply drag the contents of the new zip file to the game directory again and replace files *(You will not lose your shader targets)*.

<p float="left">
    <img src="GithubContent/Update/step1.png" width="49%" />
    <img src="GithubContent/Update/step2.png" width="49%" />
</p>

When you boot into the game the you will need to recompile the modified shaders. Just pop up the modified shaders menu and click ```Recompile All```. This will ensure that you are using the up to date compiled shader blobs.

![step3](GithubContent/Update/step3.png)

And your done!