@echo off
setlocal EnableExtensions DisableDelayedExpansion

rem Jiedian Manager GitHub publisher - CMD-safe version
set "REPO_URL=https://github.com/mxw1589/jiedian.git"
set "SOURCE_DIR=%~dp0"
set "WORK_DIR="
set "ORIGIN_URL="
set "BRANCH="

where git >nul 2>&1
if errorlevel 1 goto no_git

rem Use this folder if it is already a Git checkout; otherwise clone main.
if exist "%SOURCE_DIR%.git\config" goto use_local

goto clone_repo

:use_local
set "WORK_DIR=%SOURCE_DIR%"
goto enter_work

:clone_repo
set "WORK_DIR=%TEMP%\jiedian-push-%RANDOM%-%RANDOM%"
echo [1/5] Cloning GitHub main into a temporary working copy...
git clone --branch main --single-branch "%REPO_URL%" "%WORK_DIR%"
if errorlevel 1 goto failed
echo [2/5] Syncing project files into the checkout; preserving GitHub workflows...
robocopy "%SOURCE_DIR%" "%WORK_DIR%" /MIR /R:2 /W:2 /XD .git .github __pycache__ .pytest_cache .venv node_modules /XF *.zip *.pyc
if errorlevel 8 goto failed

:enter_work
pushd "%WORK_DIR%"
if errorlevel 1 goto failed

for /f "delims=" %%U in ('git remote get-url origin 2^>nul') do set "ORIGIN_URL=%%U"
if /i "%ORIGIN_URL%"=="%REPO_URL%" goto check_branch
if /i "%ORIGIN_URL%"=="git@github.com:mxw1589/jiedian.git" goto check_branch
echo [ERROR] origin is not the expected repository: %ORIGIN_URL%
goto failed_pop

:check_branch
for /f "delims=" %%B in ('git branch --show-current 2^>nul') do set "BRANCH=%%B"
if /i not "%BRANCH%"=="main" goto wrong_branch

echo [3/5] Staging project changes...
git add -A
if errorlevel 1 goto failed_pop

git diff --cached --quiet
if errorlevel 2 goto failed_pop
if errorlevel 1 goto commit_changes
echo No changes to commit.
goto sync_remote

:commit_changes
git commit -m "Jiedian Manager 1.5.51 Hotfix 4: Tsubasa IP subscription and updater fix"
if errorlevel 1 goto failed_pop

:sync_remote
echo [4/5] Fetching and rebasing on GitHub main...
git pull --rebase origin main
if errorlevel 1 goto failed_pop

echo [5/5] Pushing to GitHub...
git push -u origin main
if errorlevel 1 goto failed_pop

echo [SUCCESS] GitHub main updated successfully.
popd
if /i not "%WORK_DIR%"=="%SOURCE_DIR%" echo Temporary checkout: "%WORK_DIR%"
pause
exit /b 0

:wrong_branch
echo [ERROR] Current branch is "%BRANCH%". Switch to main before publishing.
goto failed_pop

:no_git
echo [ERROR] Git for Windows is not installed or Git is not in PATH.
echo Install Git for Windows, reopen this window, then run this file again.
goto failed

:failed_pop
popd
:failed
echo [FAILED] Nothing was force-pushed. No force-push was used. Check the Git error above, authentication, and merge conflicts.
pause
exit /b 1
