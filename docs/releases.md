# Publishing a release

Open a pull request against `main` with the intended stable version in `RELEASE_VERSION`. When GitHub merges the PR, the verification workflow runs both the n8n upgrade/restore and Windmill worker jobs on the merged commit. The publisher proceeds only after both jobs pass and the version changed in that push.

The publisher uses the workflow's GitHub token to create a draft, compare its assets with the local source archive and checksum, publish the draft, and verify that signed-out downloads match. Check the workflow summary and the release page before linking the release.

To retry a release from the current main commit, open **Actions → Verify workflow hosting guides → Run workflow**, select **main**, and enter its full commit SHA. The jobs rerun on that exact SHA. If the version already has a release, the workflow only continues when its target and assets match. A partial draft, mismatched bytes, a moved main branch, or an unexpected tag needs maintainer review before retrying. Never replace a published asset under the same version.
