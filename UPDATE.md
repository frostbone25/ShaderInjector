# Update Guide

For existing users who already have the mod installed and want to learn how to update...

## Shader cache with reLink

Both layouts include the same cache revision. Compatible reLink builds
keep the cache on ordinary updates and rebuild it when the author changes
that revision. If you remove Shader Injector, leave reLink installed for
one normal launch so it can process the removal. Remove the DLL and its
manifest together using the same installer. If you also remove reLink,
use the [manual cache instructions](INSTALL.md#step-1-delete-game-shader-cache).

## Switching installation methods

Close the game and back up your settings. Extract one complete ZIP at
the game root containing `End`. Update `dsound.dll` and `reLink.json` together.
Both layouts use the same files except for the location of `dsound.dll`.
If you disabled a manual standalone installation in reLink, re-enable it
before updating or switching layouts so no `dsound.dll.disabled` copy remains.

To switch with Vortex, uninstall the previous version in Vortex and deploy
the new one. For a manual switch, remove Shader Injector’s old DLL from
`End/Binaries/Win64` (standalone) or `End/Mods/ShaderInjector` (managed).
Remove any obsolete Shader Injector `reFramework.json` from that mod folder.
Keep `End/Binaries/Win64/ShaderInjector.ini` for your existing preferences.
An optional `ShaderInjector.ini.defaults` seeds missing settings on first run.
Follow [Step 2](INSTALL.md#step-2-install-the-mod) for the new layout.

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
